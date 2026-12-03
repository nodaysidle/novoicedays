#!/usr/bin/env python3
"""NovoiceDays — local-first, privacy-focused system-wide dictation engine for Omarchy."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Any

APP_ID = "arch.novoicedays"
CONFIG_DIR = Path.home() / ".config" / "novoicedays"
CONFIG_PATH = CONFIG_DIR / "config.json"
DATA_DIR = Path.home() / ".local" / "share" / "novoicedays"
HISTORY_PATH = DATA_DIR / "history.json"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()) / "novoicedays"
STATE_PATH = RUNTIME_DIR / "state.json"
PID_PATH = RUNTIME_DIR / "recorder.pid"
AUDIO_PATH = RUNTIME_DIR / "recording.wav"
HYPR_BINDINGS_PATH = Path.home() / ".config" / "hypr" / "bindings.lua"

MAX_RESPONSE_BYTES = 512 * 1024  # 512 KB cap on API responses
MAX_TRANSCRIPT_CHARS = 16000
MAX_HISTORY_ITEMS = 50
MAX_HINTS = 40
MAX_HINT_CHARS = 80
HTTP_TIMEOUT_SEC = 25

API_KEY_NAMES = (
    "MISTRAL_API_KEY",
    "DEEPGRAM_API_KEY",
    "ANTHROPIC_API_KEY",
    "DEEPSEEK_API_KEY",
)

STT_MODELS = {
    "mistral": [
        {"value": "voxtral-mini-transcribe-3-0", "label": "Voxtral Mini 3.0 (Fastest)"},
        {"value": "voxtral-mini-latest", "label": "Voxtral Mini (Latest)"},
        {"value": "voxtral-small-transcribe-3-0", "label": "Voxtral Small 3.0"},
    ],
    "deepgram": [
        {"value": "nova-3", "label": "Nova-3"},
        {"value": "nova-2", "label": "Nova-2"},
    ],
}

POLISH_MODELS = {
    "none": [{"value": "none", "label": "Off (Raw + Voice Commands)"}],
    "anthropic": [
        {"value": "claude-haiku-5-5", "label": "Claude Haiku 5.5 (Fast)"},
        {"value": "claude-sonnet-5-5", "label": "Claude Sonnet 5.5"},
    ],
    "deepseek": [
        {"value": "deepseek-chat", "label": "DeepSeek Chat (Fast)"},
    ],
}

DEFAULT_CONFIG: dict[str, Any] = {
    "setup_completed": False,
    "stt_provider": "mistral",
    "stt_model": "voxtral-mini-transcribe-3-0",
    "polish_provider": "none",
    "polish_model": "none",
    "language": "auto",
    "hotkey": "SUPER + D",
    "paste_mode": "wtype",
    "voice_commands": True,
    "history_enabled": True,
    "hints": ["Omarchy", "Quickshell", "Hyprland", "NovoiceDays"],
}

_ENV_CACHE: dict[str, str] | None = None


def ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass


def write_private_json(path: Path, payload: Any) -> None:
    ensure_private_dir(path.parent)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    try:
        os.chmod(tmp, 0o600)
    except OSError:
        pass
    tmp.replace(path)


def load_config() -> dict[str, Any]:
    cfg = dict(DEFAULT_CONFIG)
    if CONFIG_PATH.exists():
        try:
            raw = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                for k in DEFAULT_CONFIG:
                    if k in raw:
                        cfg[k] = raw[k]
        except (OSError, json.JSONDecodeError):
            pass
    cfg["hints"] = sanitize_hints(cfg.get("hints"))
    return cfg


def save_config(updates: dict[str, Any]) -> dict[str, Any]:
    cfg = load_config()
    for key, val in updates.items():
        if key not in DEFAULT_CONFIG:
            continue
        if key == "hints":
            cfg[key] = sanitize_hints(val)
        elif key in ("setup_completed", "voice_commands", "history_enabled"):
            cfg[key] = bool(val)
        elif isinstance(val, str):
            cfg[key] = val.strip()[:120]
    write_private_json(CONFIG_PATH, cfg)
    return cfg


def sanitize_hints(raw: Any) -> list[str]:
    if isinstance(raw, str):
        items = [part.strip() for part in re.split(r"[,;\n]+", raw)]
    elif isinstance(raw, list):
        items = [str(item).strip() for item in raw]
    else:
        return list(DEFAULT_CONFIG["hints"])
    cleaned: list[str] = []
    seen: set[str] = set()
    for item in items:
        item = re.sub(r"[\r\n\t]+", " ", item).strip()[:MAX_HINT_CHARS]
        if item and item.lower() not in seen:
            seen.add(item.lower())
            cleaned.append(item)
        if len(cleaned) >= MAX_HINTS:
            break
    return cleaned


def neutralize_markup(text: str) -> str:
    """Neutralize angle brackets for sinks that default to Qt AutoText (tooltips, notifications)."""
    if not text:
        return ""
    return text.replace("<", "\u2039").replace(">", "\u203a")


def resolve_api_keys() -> dict[str, str]:
    """Read API keys from process env first, falling back to interactive/login fish env."""
    global _ENV_CACHE
    if _ENV_CACHE is not None:
        return _ENV_CACHE

    found: dict[str, str] = {}
    missing: list[str] = []
    for name in API_KEY_NAMES:
        val = os.environ.get(name, "").strip()
        if val:
            found[name] = val
        else:
            missing.append(name)

    if missing and shutil.which("fish"):
        fish_script = (
            "for k in " + " ".join(missing) + "; "
            "if set -q $k; printf '%s=%s\\n' $k (printenv $k); end; end"
        )
        try:
            res = subprocess.run(
                ["fish", "-c", fish_script],
                capture_output=True,
                text=True,
                timeout=3,
            )
            if res.returncode == 0:
                for line in res.stdout.splitlines():
                    if "=" in line:
                        k, v = line.split("=", 1)
                        k = k.strip()
                        v = v.strip()
                        if k in API_KEY_NAMES and v:
                            found[k] = v
        except (OSError, subprocess.SubprocessError):
            pass

    _ENV_CACHE = found
    return found


def load_history() -> list[dict[str, Any]]:
    if not HISTORY_PATH.exists():
        return []
    try:
        data = json.loads(HISTORY_PATH.read_text(encoding="utf-8"))
        if isinstance(data, list):
            return [x for x in data if isinstance(x, dict)][:MAX_HISTORY_ITEMS]
    except (OSError, json.JSONDecodeError):
        pass
    return []


def append_history(text: str, provider: str, polish: str) -> None:
    cfg = load_config()
    if not cfg.get("history_enabled", True):
        return
    items = load_history()
    entry = {
        "id": uuid.uuid4().hex[:10],
        "timestamp": int(time.time()),
        "text": text[:MAX_TRANSCRIPT_CHARS],
        "provider": provider,
        "polish": polish,
        "words": len(text.split()),
    }
    items.insert(0, entry)
    write_private_json(HISTORY_PATH, items[:MAX_HISTORY_ITEMS])


def clear_history() -> None:
    if HISTORY_PATH.exists():
        try:
            HISTORY_PATH.unlink()
        except OSError:
            pass


def delete_history_item(item_id: str) -> list[dict[str, Any]]:
    items = [item for item in load_history() if item.get("id") != item_id]
    write_private_json(HISTORY_PATH, items)
    return items


def load_state() -> dict[str, Any]:
    default = {
        "status": "idle",  # idle | recording | processing | done | error
        "started_at": 0,
        "last_text": "",
        "error": "",
        "updated_at": 0,
    }
    if STATE_PATH.exists():
        try:
            raw = json.loads(STATE_PATH.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                default.update(raw)
        except (OSError, json.JSONDecodeError):
            pass
    # Verify recording PID is actually alive if status == recording
    if default["status"] == "recording":
        pid = read_pid()
        if pid is None or not is_pid_alive(pid):
            default["status"] = "idle"
            save_state(default)
    return default


def save_state(state: dict[str, Any]) -> None:
    state["updated_at"] = int(time.time())
    write_private_json(STATE_PATH, state)
    notify_shell_refresh()


def notify_shell_refresh() -> None:
    if shutil.which("omarchy-shell"):
        try:
            subprocess.Popen(
                ["omarchy-shell", "-q", APP_ID, "refreshState"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass


def send_notification(title: str, body: str) -> None:
    if shutil.which("omarchy-notification-send"):
        try:
            subprocess.Popen(
                ["omarchy-notification-send", neutralize_markup(title), neutralize_markup(body)[:240]],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass


def read_pid() -> int | None:
    if not PID_PATH.exists():
        return None
    try:
        return int(PID_PATH.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        return None


def is_pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def find_recorder_cmd(output_path: Path) -> list[str] | None:
    if shutil.which("pw-record"):
        return ["pw-record", "--format=s16", "--rate=16000", "--channels=1", str(output_path)]
    if shutil.which("parecord"):
        return ["parecord", "--format=s16le", "--rate=16000", "--channels=1", "--file-format=wav", str(output_path)]
    if shutil.which("arecord"):
        return ["arecord", "-f", "S16_LE", "-r", "16000", "-c", "1", "-t", "wav", str(output_path)]
    return None


def check_environment() -> dict[str, Any]:
    keys = resolve_api_keys()
    has_recorder = any(shutil.which(cmd) for cmd in ("pw-record", "parecord", "arecord"))
    has_wtype = bool(shutil.which("wtype"))
    has_wl_copy = bool(shutil.which("wl-copy"))
    has_stt = bool(keys.get("MISTRAL_API_KEY") or keys.get("DEEPGRAM_API_KEY"))
    return {
        "recorder": has_recorder,
        "wtype": has_wtype,
        "wl_copy": has_wl_copy,
        "keys": {k: (k in keys) for k in API_KEY_NAMES},
        "ready": has_recorder and (has_wtype or has_wl_copy) and has_stt,
    }


def start_recording() -> dict[str, Any]:
    state = load_state()
    if state["status"] == "recording":
        return {"ok": True, "status": "recording"}

    ensure_private_dir(RUNTIME_DIR)
    if AUDIO_PATH.exists():
        try:
            AUDIO_PATH.unlink()
        except OSError:
            pass

    cmd = find_recorder_cmd(AUDIO_PATH)
    if not cmd:
        err = "No audio recorder found (install pipewire pw-record)."
        save_state({**state, "status": "error", "error": err})
        send_notification("NovoiceDays", err)
        return {"ok": False, "error": err}

    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    PID_PATH.write_text(str(proc.pid), encoding="utf-8")
    try:
        os.chmod(PID_PATH, 0o600)
    except OSError:
        pass

    new_state = {
        "status": "recording",
        "started_at": int(time.time()),
        "last_text": state.get("last_text", ""),
        "error": "",
    }
    save_state(new_state)
    return {"ok": True, "status": "recording", "pid": proc.pid}


def stop_recorder_process() -> None:
    pid = read_pid()
    if pid is not None and is_pid_alive(pid):
        try:
            os.kill(pid, signal.SIGINT)
        except OSError:
            pass
        for _ in range(25):
            if not is_pid_alive(pid):
                break
            time.sleep(0.04)
        if is_pid_alive(pid):
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass
            time.sleep(0.05)
    if PID_PATH.exists():
        try:
            PID_PATH.unlink()
        except OSError:
            pass


def cancel_recording() -> dict[str, Any]:
    stop_recorder_process()
    if AUDIO_PATH.exists():
        try:
            AUDIO_PATH.unlink()
        except OSError:
            pass
    state = load_state()
    save_state({**state, "status": "idle", "error": ""})
    return {"ok": True, "status": "idle"}


def apply_voice_commands(text: str) -> str:
    """Process spoken punctuation and editing commands deterministically."""
    if not text:
        return ""

    # 1. Handle destructive/undo voice commands sequentially
    # Split on undo commands while keeping them in order
    undo_pattern = re.compile(
        r"\b(scratch that|undo that|delete that|delete last sentence|remove last sentence|delete last word|undo last word|clear all|start over)\b[.,!?]*",
        re.IGNORECASE,
    )
    parts = undo_pattern.split(text)
    buf = ""
    i = 0
    while i < len(parts):
        chunk = parts[i]
        if i % 2 == 0:
            buf += chunk
        else:
            cmd = chunk.lower().strip()
            if cmd in ("clear all", "start over"):
                buf = ""
            elif cmd in ("delete last word", "undo last word"):
                buf = re.sub(r"\s*\S+\s*$", "", buf)
            else:
                # scratch that / delete last sentence
                stripped = buf.rstrip()
                # Remove trailing sentence after ., !, ?, or newline
                m = re.search(r"([.!?]\s+|\n+)[^.!?\n]+[.!?]?\s*$", stripped)
                if m:
                    buf = stripped[: m.start(1) + len(m.group(1))]
                else:
                    buf = ""
        i += 1

    # 2. Spoken punctuation & formatting replacements
    replacements = [
        (r"\bnew paragraph\b[.,]?", "\n\n"),
        (r"\b(?:new line|newline)\b[.,]?", "\n"),
        (r"\b(?:period|full stop)\b", "."),
        (r"\bcomma\b", ","),
        (r"\bquestion mark\b", "?"),
        (r"\b(?:exclamation mark|exclamation point)\b", "!"),
        (r"\bsemicolon\b", ";"),
        (r"\bcolon\b", ":"),
        (r"\bopen quote\b", '"'),
        (r"\bclose quote\b", '"'),
        (r"\bem dash\b", " — "),
    ]
    out = buf
    for pat, rep in replacements:
        out = re.sub(pat, rep, out, flags=re.IGNORECASE)

    # Clean up whitespace around punctuation
    out = re.sub(r"[ \t]+([.,?!;:])", r"\1", out)
    out = re.sub(r"([.,?!;:])([A-Za-z0-9])", r"\1 \2", out)
    out = re.sub(r"[ \t]{2,}", " ", out)
    out = re.sub(r" *\n *", "\n", out)
    out = out.strip()

    # Capitalize start of text and after sentence-ending punctuation
    if out:
        out = out[0].upper() + out[1:]
        out = re.sub(
            r"([.!?]\s+|\n+)([a-z])",
            lambda m: m.group(1) + m.group(2).upper(),
            out,
        )
    return out


def apply_hints(text: str, hints: list[str]) -> str:
    """Apply spelling and phrase hints (both 'wrong -> Right' and exact-casing terms)."""
    if not text or not hints:
        return text
    out = text
    for hint in hints:
        if "->" in hint:
            src, dst = [p.strip() for p in hint.split("->", 1)]
            if src and dst:
                out = re.sub(rf"\b{re.escape(src)}\b", lambda _: dst, out, flags=re.IGNORECASE)
        else:
            out = re.sub(rf"\b{re.escape(hint)}\b", lambda _: hint, out, flags=re.IGNORECASE)
    return out


def http_json_request(url: str, headers: dict[str, str], body: bytes, method: str = "POST") -> dict[str, Any]:
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT_SEC) as resp:
            raw = resp.read(MAX_RESPONSE_BYTES + 1)
            if len(raw) > MAX_RESPONSE_BYTES:
                raise RuntimeError("API response exceeded size limit")
            return json.loads(raw.decode("utf-8"))
    except urllib.error.HTTPError as exc:
        err_body = exc.read(1024).decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code}: {err_body[:160]}") from exc
    except urllib.error.URLError as exc:
        raise RuntimeError(f"Network error: {exc.reason}") from exc


def transcribe_deepgram(audio_bytes: bytes, api_key: str, model: str, language: str, hints: list[str]) -> str:
    params: list[tuple[str, str]] = [
        ("model", model or "nova-3"),
        ("smart_format", "true"),
        ("punctuate", "true"),
    ]
    if language and language != "auto":
        params.append(("language", language))

    # Pass plain terms as keyterms (Nova-3) or keywords (Nova-2)
    plain_terms = [h.split("->", 1)[-1].strip() for h in hints if h.strip()][:25]
    if plain_terms:
        param_name = "keyterm" if (model or "nova-3").startswith("nova-3") else "keywords"
        for term in plain_terms:
            params.append((param_name, term))

    query = urllib.parse.urlencode(params)
    url = f"https://api.deepgram.com/v1/listen?{query}"
    data = http_json_request(
        url,
        headers={
            "Authorization": f"Token {api_key}",
            "Content-Type": "audio/wav",
        },
        body=audio_bytes,
    )
    channels = data.get("results", {}).get("channels", [])
    if not channels:
        return ""
    alts = channels[0].get("alternatives", [])
    if not alts:
        return ""
    return str(alts[0].get("transcript", "")).strip()


def transcribe_mistral(audio_bytes: bytes, api_key: str, model: str, language: str) -> str:
    boundary = f"----NovoiceDays{uuid.uuid4().hex}"
    parts: list[bytes] = []

    def add_field(name: str, value: str) -> None:
        parts.append(
            f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n".encode("utf-8")
        )

    add_field("model", model or "voxtral-mini-latest")
    if language and language != "auto":
        add_field("language", language)

    parts.append(
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"recording.wav\"\r\n"
        f"Content-Type: audio/wav\r\n\r\n".encode("utf-8")
    )
    parts.append(audio_bytes)
    parts.append(f"\r\n--{boundary}--\r\n".encode("utf-8"))
    body = b"".join(parts)

    data = http_json_request(
        "https://api.mistral.ai/v1/audio/transcriptions",
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
        body=body,
    )
    return str(data.get("text", "")).strip()


def polish_text(
    text: str,
    provider: str,
    model: str,
    hints: list[str],
    keys: dict[str, str],
) -> str:
    if not text or provider == "none":
        return text

    hint_line = ""
    if hints:
        hint_line = "\nPreferred spellings / jargon / replacements:\n- " + "\n- ".join(hints)

    system_prompt = (
        "You are a dictation post-processor. Clean up the user's dictated transcript: "
        "remove filler words (um, uh, like when used as filler), fix punctuation and capitalization, "
        "and apply any preferred spellings. Preserve the speaker's exact meaning, wording, and tone. "
        "Do NOT answer questions or add commentary. Output ONLY the cleaned text."
        + hint_line
    )

    if provider == "anthropic":
        key = keys.get("ANTHROPIC_API_KEY", "")
        if not key:
            return text
        payload = json.dumps(
            {
                "model": model or "claude-haiku-5-5",
                "max_tokens": 1024,
                "system": system_prompt,
                "messages": [{"role": "user", "content": text}],
            }
        ).encode("utf-8")
        data = http_json_request(
            "https://api.anthropic.com/v1/messages",
            headers={
                "x-api-key": key,
                "anthropic-version": "2023-06-01",
                "content-type": "application/json",
            },
            body=payload,
        )
        content = data.get("content", [])
        if content and isinstance(content, list):
            polished = "".join(
                block.get("text", "") for block in content if isinstance(block, dict) and block.get("type") == "text"
            ).strip()
            return polished[:MAX_TRANSCRIPT_CHARS] if polished else text

    elif provider == "deepseek":
        key = keys.get("DEEPSEEK_API_KEY", "")
        if not key:
            return text
        payload = json.dumps(
            {
                "model": model or "deepseek-chat",
                "temperature": 0.1,
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": text},
                ],
            }
        ).encode("utf-8")
        data = http_json_request(
            "https://api.deepseek.com/chat/completions",
            headers={
                "Authorization": f"Bearer {key}",
                "Content-Type": "application/json",
            },
            body=payload,
        )
        choices = data.get("choices", [])
        if choices and isinstance(choices, list):
            polished = str(choices[0].get("message", {}).get("content", "")).strip()
            return polished[:MAX_TRANSCRIPT_CHARS] if polished else text

    return text


def inject_text(text: str, paste_mode: str = "wtype") -> tuple[bool, str]:
    """Type or paste text into the currently focused Wayland window."""
    if not text:
        return True, "empty"

    if paste_mode == "clipboard" and shutil.which("wl-copy"):
        subprocess.run(["wl-copy"], input=text, text=True, timeout=3, check=False)
        if shutil.which("wtype"):
            subprocess.run(["wtype", "-M", "ctrl", "-k", "v", "-m", "ctrl"], timeout=3, check=False)
            return True, "clipboard"
        return True, "wl-copy"

    if shutil.which("wtype"):
        lines = text.split("\n")
        for idx, line in enumerate(lines):
            if line:
                res = subprocess.run(["wtype", "--", line], capture_output=True, text=True, timeout=8)
                if res.returncode != 0:
                    break
            if idx < len(lines) - 1:
                subprocess.run(["wtype", "-k", "Return"], capture_output=True, timeout=3)
        else:
            return True, "wtype"

    if shutil.which("wl-copy"):
        subprocess.run(["wl-copy"], input=text, text=True, timeout=3, check=False)
        return True, "wl-copy"

    return False, "No typing tool (wtype) or wl-copy available"


def stop_and_transcribe() -> dict[str, Any]:
    state = load_state()
    stop_recorder_process()

    if not AUDIO_PATH.exists():
        save_state({**state, "status": "idle", "error": ""})
        return {"ok": False, "error": "No recording captured"}

    try:
        audio_bytes = AUDIO_PATH.read_bytes()
    finally:
        # Delete audio immediately for local-first privacy
        try:
            AUDIO_PATH.unlink()
        except OSError:
            pass

    # Ignore tiny accidental taps (< ~0.15s of 16kHz 16-bit mono PCM = 4800 bytes)
    if len(audio_bytes) < 5000:
        save_state({**state, "status": "idle", "error": ""})
        return {"ok": True, "text": "", "skipped": "too_short"}

    save_state({**state, "status": "processing", "error": ""})

    cfg = load_config()
    keys = resolve_api_keys()
    provider = cfg.get("stt_provider", "deepgram")
    model = cfg.get("stt_model", "nova-3")
    language = cfg.get("language", "auto")
    hints = cfg.get("hints", [])

    # Fallback automatically if selected provider key isn't set
    if provider == "deepgram" and not keys.get("DEEPGRAM_API_KEY") and keys.get("MISTRAL_API_KEY"):
        provider = "mistral"
        model = "voxtral-mini-latest"
    elif provider == "mistral" and not keys.get("MISTRAL_API_KEY") and keys.get("DEEPGRAM_API_KEY"):
        provider = "deepgram"
        model = "nova-3"

    try:
        if provider == "mistral":
            key = keys.get("MISTRAL_API_KEY", "")
            if not key:
                raise RuntimeError("MISTRAL_API_KEY is not set in your shell.")
            transcript = transcribe_mistral(audio_bytes, key, model, language)
        else:
            key = keys.get("DEEPGRAM_API_KEY", "")
            if not key:
                raise RuntimeError("DEEPGRAM_API_KEY is not set in your shell.")
            transcript = transcribe_deepgram(audio_bytes, key, model, language, hints)
    except Exception as exc:
        err = str(exc)[:200]
        save_state({**state, "status": "error", "error": err})
        send_notification("NovoiceDays Error", err)
        return {"ok": False, "error": err}

    if not transcript:
        save_state({**state, "status": "idle", "error": ""})
        return {"ok": True, "text": ""}

    if cfg.get("voice_commands", True):
        transcript = apply_voice_commands(transcript)

    transcript = apply_hints(transcript, hints)

    polish_prov = cfg.get("polish_provider", "none")
    polish_mod = cfg.get("polish_model", "none")
    if polish_prov != "none" and transcript:
        try:
            transcript = polish_text(transcript, polish_prov, polish_mod, hints, keys)
        except Exception:
            # Never lose a transcript if polishing fails
            pass

    transcript = transcript.strip()[:MAX_TRANSCRIPT_CHARS]
    if not transcript:
        save_state({**state, "status": "idle", "error": ""})
        return {"ok": True, "text": ""}

    append_history(transcript, provider, polish_prov)
    ok_inject, method = inject_text(transcript, cfg.get("paste_mode", "wtype"))
    if method == "wl-copy":
        send_notification("NovoiceDays", "Copied to clipboard (paste with Ctrl+V).")

    save_state({
        "status": "done",
        "started_at": 0,
        "last_text": transcript,
        "error": "" if ok_inject else method,
    })
    return {"ok": ok_inject, "text": transcript, "method": method}


def validate_hotkey(hotkey: str) -> str:
    cleaned = re.sub(r"\s+", " ", hotkey.strip())
    if not cleaned or len(cleaned) > 64:
        raise ValueError("Hotkey must be 1-64 characters.")
    if not re.fullmatch(r"[A-Za-z0-9_+ ]+", cleaned):
        raise ValueError("Hotkey may only contain letters, digits, '+', '_', and spaces.")
    return cleaned


def apply_hypr_hotkey(hotkey: str) -> dict[str, Any]:
    cleaned = validate_hotkey(hotkey)
    script_path = Path(__file__).resolve()
    start_cmd = f"{script_path} start"
    stop_cmd = f"{script_path} stop"

    # Only modifier keysym triggers (e.g. Alt_R, ISO_Level3_Shift) need ignore_mods on press;
    # setting ignore_mods on regular keys like SUPER + D would grab bare 'd' everywhere.
    key_token = cleaned.split("+")[-1].strip()
    modifier_keysyms = {
        "Alt_R", "Alt_L", "ISO_Level3_Shift", "Super_R", "Super_L",
        "Control_R", "Control_L", "Shift_R", "Shift_L",
    }
    opts = ", { ignore_mods = true }" if key_token in modifier_keysyms else ""

    block = (
        "-- BEGIN NOVOICEDAYS HOTKEY\n"
        f'o.bind_hold("{cleaned}", "NovoiceDays dictate (hold)", "{start_cmd}", '
        f'"NovoiceDays stop", "{stop_cmd}"{opts})\n'
        "-- END NOVOICEDAYS HOTKEY\n"
    )

    if not HYPR_BINDINGS_PATH.exists():
        HYPR_BINDINGS_PATH.parent.mkdir(parents=True, exist_ok=True)
        HYPR_BINDINGS_PATH.write_text(block, encoding="utf-8")
    else:
        content = HYPR_BINDINGS_PATH.read_text(encoding="utf-8")
        pattern = re.compile(r"-- BEGIN NOVOICEDAYS HOTKEY\n.*?-- END NOVOICEDAYS HOTKEY\n?", re.DOTALL)
        if pattern.search(content):
            new_content = pattern.sub(block, content)
        else:
            sep = "" if content.endswith("\n") else "\n"
            new_content = content + sep + "\n" + block
        HYPR_BINDINGS_PATH.write_text(new_content, encoding="utf-8")

    save_config({"hotkey": cleaned})

    reloaded = False
    if shutil.which("hyprctl"):
        res = subprocess.run(["hyprctl", "reload"], capture_output=True, text=True, timeout=5)
        reloaded = res.returncode == 0

    return {"ok": True, "hotkey": cleaned, "reloaded": reloaded}


def get_full_status() -> dict[str, Any]:
    return {
        "config": load_config(),
        "state": load_state(),
        "env": check_environment(),
        "history": load_history(),
        "models": {"stt": STT_MODELS, "polish": POLISH_MODELS},
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="novoicedays")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("start")
    sub.add_parser("stop")
    sub.add_parser("cancel")
    sub.add_parser("toggle")
    sub.add_parser("status")
    sub.add_parser("clear-history")

    p_del = sub.add_parser("delete-history")
    p_del.add_argument("id")

    p_cfg = sub.add_parser("set-config")
    p_cfg.add_argument("--json", required=True, help="JSON object of config keys to update")

    p_hk = sub.add_parser("set-hotkey")
    p_hk.add_argument("hotkey")

    p_type = sub.add_parser("type-text")
    p_type.add_argument("text")

    p_copy = sub.add_parser("copy-text")
    p_copy.add_argument("text")

    args = parser.parse_args(argv)

    if args.cmd == "start":
        res = start_recording()
    elif args.cmd == "stop":
        res = stop_and_transcribe()
    elif args.cmd == "cancel":
        res = cancel_recording()
    elif args.cmd == "toggle":
        st = load_state()
        res = stop_and_transcribe() if st["status"] == "recording" else start_recording()
    elif args.cmd == "status":
        res = get_full_status()
    elif args.cmd == "clear-history":
        clear_history()
        res = {"ok": True, "history": []}
    elif args.cmd == "delete-history":
        res = {"ok": True, "history": delete_history_item(args.id)}
    elif args.cmd == "set-config":
        updates = json.loads(args.json)
        res = {"ok": True, "config": save_config(updates)}
    elif args.cmd == "set-hotkey":
        try:
            res = apply_hypr_hotkey(args.hotkey)
        except ValueError as exc:
            res = {"ok": False, "error": str(exc)}
    elif args.cmd == "type-text":
        cfg = load_config()
        ok, method = inject_text(args.text, cfg.get("paste_mode", "wtype"))
        res = {"ok": ok, "method": method}
    elif args.cmd == "copy-text":
        if shutil.which("wl-copy"):
            subprocess.run(["wl-copy"], input=args.text, text=True, timeout=3, check=False)
            res = {"ok": True}
        else:
            res = {"ok": False, "error": "wl-copy not found"}
    else:
        res = {"ok": False, "error": "Unknown command"}

    print(json.dumps(res, ensure_ascii=False))
    return 0 if res.get("ok", True) else 1


if __name__ == "__main__":
    sys.exit(main())
