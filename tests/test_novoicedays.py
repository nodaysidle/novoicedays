import fcntl
import http.client
import io
import json
import os
import signal
import stat
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import novoicedays


class _FakeHTTPResponse:
    def __init__(self, payload: bytes) -> None:
        self._payload = payload

    def read(self, n: int = -1) -> bytes:
        return self._payload if n < 0 else self._payload[:n]

    def __enter__(self) -> "_FakeHTTPResponse":
        return self

    def __exit__(self, *args: object) -> None:
        return None


class NovoiceDaysTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmpdir = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmpdir.name)
        self._patches = [
            mock.patch.object(novoicedays, "CONFIG_DIR", self.tmp / "config"),
            mock.patch.object(novoicedays, "CONFIG_PATH", self.tmp / "config" / "config.json"),
            mock.patch.object(novoicedays, "DATA_DIR", self.tmp / "data"),
            mock.patch.object(novoicedays, "HISTORY_PATH", self.tmp / "data" / "history.json"),
            mock.patch.object(novoicedays, "RUNTIME_DIR", self.tmp / "runtime"),
            mock.patch.object(novoicedays, "STATE_PATH", self.tmp / "runtime" / "state.json"),
            mock.patch.object(novoicedays, "PID_PATH", self.tmp / "runtime" / "recorder.pid"),
            mock.patch.object(novoicedays, "AUDIO_PATH", self.tmp / "runtime" / "recording.wav"),
            mock.patch.object(novoicedays, "LEVEL_PATH", self.tmp / "runtime" / "level"),
            mock.patch.object(novoicedays, "LOCK_PATH", self.tmp / "runtime" / "lifecycle.lock"),
            mock.patch.object(novoicedays, "HYPR_BINDINGS_PATH", self.tmp / "hypr" / "bindings.lua"),
            mock.patch.object(novoicedays, "notify_shell_refresh"),
            mock.patch.object(novoicedays, "send_notification"),
        ]
        for p in self._patches:
            p.start()
        novoicedays.clear_env_cache()

    def tearDown(self) -> None:
        for p in reversed(self._patches):
            p.stop()
        novoicedays.clear_env_cache()
        self._tmpdir.cleanup()

    # --- Voice commands & hints ---

    def test_voice_commands_punctuation(self):
        raw = "hello world comma how are you question mark new line i am fine period"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "Hello world, how are you?\nI am fine.")

    def test_voice_commands_undo_after_spoken_punctuation(self):
        raw = "first sentence period bad sentence scratch that second sentence period"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "First sentence. Second sentence.")

    def test_voice_commands_delete_last_word(self):
        raw = "send to bob delete last word alice period"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "Send to alice.")

    def test_voice_commands_preserves_decimals_filenames_times_numbers(self):
        raw = "pi is 3.14 in novoicedays.py at 10:30 for 1,000 users"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "Pi is 3.14 in novoicedays.py at 10:30 for 1,000 users")

    def test_hints_replacement_casing_and_punctuation_terms(self):
        hints = ["Omarchy", "Quickshell", "no voice days -> NovoiceDays", "C++", ".NET"]
        out = novoicedays.apply_hints(
            "I use omarchy with quickshell, c++, .net, example.net, and no voice days",
            hints,
        )
        self.assertEqual(
            out,
            "I use Omarchy with Quickshell, C++, .NET, example.net, and NovoiceDays",
        )

    def test_hints_force_nodaysidle_spelling(self):
        hints = ["nodaysidle", "No Days Idle -> nodaysidle", "no-days-idle -> nodaysidle"]
        out = novoicedays.apply_hints(
            "NoDaysIdle ships, No Days Idle again, no-days-idle, Nodaysidle.",
            hints,
        )
        self.assertEqual(out, "nodaysidle ships, nodaysidle again, nodaysidle, nodaysidle.")
        # Voxtral has returned "No Day's Idle"; both apostrophe forms must map too.
        hints += ["No Day's Idle -> nodaysidle", "No Day\u2019s Idle -> nodaysidle"]
        out = novoicedays.apply_hints("Open the No Day's Idle vault, the No Day\u2019s Idle repo.", hints)
        self.assertEqual(out, "Open the nodaysidle vault, the nodaysidle repo.")

    def test_bias_terms_take_targets_and_dedupe(self):
        hints = ["Omarchy", "No Days Idle -> nodaysidle", "nodaysidle", "omarchy", "  ", "x -> "]
        self.assertEqual(novoicedays.bias_terms(hints), ["Omarchy", "nodaysidle"])

    def test_openrouter_request_and_language_detection(self):
        for model in novoicedays.STT_MODELS["openrouter"]:
            with mock.patch.object(novoicedays, "http_json_request", return_value={"text": " Živjo! ", "language": "sl"}) as req:
                out = novoicedays.transcribe_openrouter(
                    b"wav", "token", model["value"], "auto", ["omarky -> Omarchy", "Omarchy"]
                )
            self.assertEqual(out, ("Živjo!", "sl"))
            self.assertEqual(req.call_args.args[0], "https://openrouter.ai/api/v1/audio/transcriptions")
            self.assertEqual(req.call_args.kwargs["headers"]["Authorization"], "Bearer token")
            payload = json.loads(req.call_args.kwargs["body"])
            self.assertEqual(payload["input_audio"], {"format": "wav", "data": "d2F2"})
            self.assertEqual(payload["keyterms"], ["Omarchy"])
            self.assertEqual(payload["model"], model["value"])
            self.assertNotIn("language", payload)
            self.assertEqual("provider" in payload, model["value"] == novoicedays.MAI)

    def test_pinned_language_and_style(self):
        with mock.patch.object(novoicedays, "http_json_request", return_value={"text": "Ciao."}) as req:
            result = novoicedays.transcribe_openrouter(b"a", "key", novoicedays.MAI, "it", [], "verbatim")
        payload = json.loads(req.call_args.kwargs["body"])
        self.assertEqual(result, ("Ciao.", "it"))
        self.assertNotIn("keyterms", payload)
        self.assertEqual(payload["language"], "it")
        self.assertEqual(payload["provider"]["options"]["azure"]["enhancedMode"]["modelOptions"]["transcribeStyle"], "verbatim")

    def test_multilingual_commands(self):
        commands = novoicedays.apply_voice_commands
        self.assertEqual(commands("ciao virgola come stai punto interrogativo", "ita"), "Ciao, come stai?")
        self.assertEqual(commands("prej izbriši vse živjo vejica svet pika nova vrstica čaj", "sl"), "Živjo, svet.\nČaj")
        self.assertEqual(commands("ciao mondo cancella l’ultima parola", "it"), "Ciao")
        self.assertEqual(commands("Punto is a car", "en"), "Punto is a car")

    def test_remember_updates_only_target_and_keeps_other_hints(self):
        novoicedays.save_config({"hints": ["Quickshell", "omarky -> Other"]})
        novoicedays.append_history("Use Omarky.", "openrouter", "none", model=novoicedays.MAI, language="en")
        row = novoicedays.load_history()[0]
        self.assertEqual((row["model"], row["language"]), (novoicedays.MAI, "en"))
        with self.assertRaises(ValueError):
            novoicedays.remember("mar", "other", row["id"])
        novoicedays.remember("Omarky", "Omarchy", row["id"])
        self.assertEqual(novoicedays.load_history()[0]["text"], "Use Omarchy.")
        self.assertEqual(novoicedays.load_config()["hints"], ["Omarky -> Omarchy", "Quickshell"])

    def test_retry_opt_in_and_expiration(self):
        for keep in (False, True):
            novoicedays.save_config({"retry_audio": keep})
            novoicedays.save_state({"status": "idle"})
            clip = b"RIFF" + b"x" * 5500
            novoicedays.AUDIO_PATH.write_bytes(clip)
            with (mock.patch.object(novoicedays, "resolve_api_keys", return_value={"MISTRAL_API_KEY": "old"}),
                  mock.patch.object(novoicedays.subprocess, "Popen"), mock.patch.object(novoicedays, "http_json_request") as http):
                self.assertEqual(novoicedays.stop_and_transcribe()["error_code"], "missing_key")
                http.assert_not_called()
            self.assertEqual(novoicedays._retry_available(novoicedays.load_state()), keep)
            self.assertEqual(novoicedays._retry_path().exists(), keep)
        with mock.patch.object(novoicedays.time, "time", return_value=time.time()+70):
            self.assertFalse(novoicedays.stop_and_transcribe(retry=True)["ok"])
        with (mock.patch.object(novoicedays, "resolve_api_keys", return_value={"OPENROUTER_API_KEY": "k"}),
              mock.patch.object(novoicedays, "transcribe_openrouter", return_value=("Ok", "en")) as transcribe,
              mock.patch.object(novoicedays, "inject_text", return_value=(True, "wtype"))):
            self.assertTrue(novoicedays.stop_and_transcribe(retry=True)["ok"])
            self.assertEqual(transcribe.call_args.args[0], clip)
        self.assertFalse(novoicedays._retry_path().exists())

    def test_retry_cleanup_is_scoped_to_failed_session(self):
        novoicedays.save_config({"retry_audio": True})
        novoicedays.save_state({"status": "error", "error_code": "network", "session_id": "new"})
        with mock.patch.object(novoicedays.subprocess, "Popen"):
            novoicedays._keep_failed_audio(b"wav", "new")
        path = novoicedays._retry_path()
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        with mock.patch.object(novoicedays.time, "sleep"):
            novoicedays.main(["_expire", "old"])
            self.assertTrue(path.exists())
            novoicedays.main(["_expire", "new"])
            self.assertFalse(path.exists())
        path.write_bytes(b"wav")
        novoicedays.save_config({"retry_audio": False})
        self.assertFalse(path.exists())
        self.assertFalse(novoicedays.save_config({"retry_audio": "false"})["retry_audio"])

    def test_word_boundaries_and_malformed_language(self):
        self.assertEqual(novoicedays.apply_hints("čaj aj žaj", ["aj -> OK"]), "čaj OK žaj")
        with mock.patch.object(novoicedays, "http_json_request", return_value={"text": "Hi", "language": "<img>"}):
            self.assertEqual(novoicedays.transcribe_openrouter(b"a", "k", novoicedays.MAI, "auto", []), ("Hi", "auto"))

    def test_api_key_excluded_from_status(self):
        with mock.patch.object(novoicedays, "resolve_api_keys", return_value={"OPENROUTER_API_KEY": "hidden-key-value"}):
            status = novoicedays.get_full_status()
        self.assertEqual(status["env"]["keys"], {"OPENROUTER_API_KEY": True})
        self.assertNotIn("hidden-key-value", json.dumps(status))

    def test_deepgram_migration_preserves_preferences(self):
        novoicedays.write_private_json(novoicedays.CONFIG_PATH, {
            "stt_provider": "deepgram", "stt_model": "nova-3", "hints": ["App"], "language": "sl"
        })
        cfg = novoicedays.load_config()
        self.assertEqual((cfg["stt_provider"], cfg["stt_model"]), ("openrouter", novoicedays.MAI))
        self.assertEqual((cfg["language"], cfg["hints"]), ("sl", ["App"]))

    def test_neutralize_markup(self):
        malicious = '<img src="https://example.invalid/x">hello<b>'
        safe = novoicedays.neutralize_markup(malicious)
        self.assertNotIn("<", safe)
        self.assertNotIn(">", safe)

    # --- Hotkey validation & Hyprland bindings ---

    def test_validate_hotkey(self):
        self.assertEqual(novoicedays.validate_hotkey("  SUPER  +  D "), "SUPER + D")
        self.assertEqual(novoicedays.validate_hotkey("Alt_R"), "Alt_R")
        for bad in ('SUPER + D"); os.execute("id', "", "+++", "+ D", "SUPER +", "SUPER + + D"):
            with self.assertRaises(ValueError):
                novoicedays.validate_hotkey(bad)

    def test_apply_hypr_hotkey_escapes_and_updates_atomically(self):
        novoicedays.HYPR_BINDINGS_PATH.parent.mkdir(parents=True, exist_ok=True)
        novoicedays.HYPR_BINDINGS_PATH.write_text(
            '-- existing\n-- BEGIN NOVOICEDAYS HOTKEY\nold\n-- END NOVOICEDAYS HOTKEY\n-- footer\n',
            encoding="utf-8",
        )
        with mock.patch.object(novoicedays.shutil, "which", return_value=None):
            res = novoicedays.apply_hypr_hotkey("ALT + D")
        self.assertTrue(res["ok"])
        self.assertEqual(res["hotkey"], "ALT + D")
        content = novoicedays.HYPR_BINDINGS_PATH.read_text(encoding="utf-8")
        self.assertIn('o.bind_hold("ALT + D"', content)
        self.assertIn("-- existing", content)
        self.assertIn("-- footer", content)
        self.assertNotIn("\nold\n", content)
        self.assertEqual(novoicedays._lua_escape('a\\b"c\nd'), 'a\\\\b\\"c\\nd')

    # --- Private file & dir security ---

    def test_write_private_json_permissions_and_no_tmp_leftover(self):
        target = self.tmp / "priv" / "secret.json"
        novoicedays.write_private_json(target, {"hello": "world"})
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(target.parent.stat().st_mode), 0o700)
        leftovers = [p for p in target.parent.iterdir() if p.name.endswith(".tmp")]
        self.assertEqual(leftovers, [])

    def test_ensure_private_dir_rejects_symlink(self):
        real_dir = self.tmp / "real"
        real_dir.mkdir()
        link = self.tmp / "symlink_dir"
        link.symlink_to(real_dir)
        with self.assertRaises(RuntimeError):
            novoicedays.ensure_private_dir(link)

    def test_dead_recorder_heal_waits_for_lifecycle_owner(self):
        # A reader (watch-level, the shell's status read) must not write "idle" while
        # stop holds the lifecycle lock between killing the recorder and saving
        # "transcribing": that hid the pill for the whole transcription.
        novoicedays.save_state({"status": "recording", "started_at": 123})
        other = os.open(novoicedays.LOCK_PATH, os.O_RDWR | os.O_CREAT, 0o600)
        try:
            fcntl.flock(other, fcntl.LOCK_EX)
            with mock.patch.object(novoicedays, "read_pid", return_value=None):
                self.assertEqual(novoicedays.load_state()["status"], "recording")
            on_disk = json.loads(novoicedays.STATE_PATH.read_text(encoding="utf-8"))
            self.assertEqual(on_disk["status"], "recording")
        finally:
            fcntl.flock(other, fcntl.LOCK_UN)
            os.close(other)

        # Nobody transitioning: a dead recorder still heals to idle...
        with mock.patch.object(novoicedays, "read_pid", return_value=None):
            self.assertEqual(novoicedays.load_state()["status"], "idle")

        # ...and the lock owner itself heals too, so start can recover a crashed recorder.
        novoicedays.save_state({"status": "recording", "started_at": 123})
        with novoicedays.lifecycle_lock(), mock.patch.object(novoicedays, "read_pid", return_value=None):
            self.assertEqual(novoicedays.load_state()["status"], "idle")

    # --- Config & model migration ---

    def test_config_defaults_migration_and_validation(self):
        cfg = novoicedays.load_config()
        self.assertEqual(cfg["hotkey"], "ALT + D")
        self.assertEqual(cfg["stt_provider"], "openrouter")
        self.assertEqual(cfg["stt_model"], novoicedays.MAI)
        self.assertEqual(cfg["polish_preset"], "clean")

        # Every earlier Voxtral choice, including the broken voxtral-small-latest,
        # migrates to the OpenRouter default.
        for old in (
            "voxtral-small-transcribe-3-1",
            "voxtral-mini-latest",
            "voxtral-small-latest",
            "voxtral-mini-transcribe-3-0",
            "voxtral-mini-transcribe-3",
        ):
            novoicedays.write_private_json(novoicedays.CONFIG_PATH, {"stt_provider": "mistral", "stt_model": old})
            self.assertEqual(novoicedays.load_config()["stt_model"], novoicedays.MAI, old)

        # Legacy invalid slugs auto-migrate
        novoicedays.write_private_json(
            novoicedays.CONFIG_PATH,
            {
                "stt_provider": "mistral",
                "stt_model": "voxtral-mini-transcribe-3-0",
                "polish_provider": "anthropic",
                "polish_model": "claude-haiku-5-5",
                "polish_preset": "invalid_preset",
                "language": "en\r\nInjected: bad",
                "paste_mode": "unknown",
            },
        )
        migrated = novoicedays.load_config()
        self.assertEqual(migrated["stt_model"], novoicedays.MAI)
        self.assertEqual(migrated["polish_model"], "none")
        self.assertEqual(migrated["polish_preset"], "clean")
        self.assertEqual(migrated["language"], "auto")
        self.assertEqual(migrated["paste_mode"], "wtype")

    # --- Pure stdlib RMS calculation ---

    def test_compute_pcm16_rms(self):
        self.assertEqual(novoicedays.compute_pcm16_rms(b""), 0.0)
        self.assertEqual(novoicedays.compute_pcm16_rms(b"\x00"), 0.0)
        silence = struct.pack("<100h", *([0] * 100))
        self.assertEqual(novoicedays.compute_pcm16_rms(silence), 0.0)
        loud = struct.pack("<100h", *([32767] * 100))
        self.assertEqual(novoicedays.compute_pcm16_rms(loud), 1.0)
        mid = struct.pack("<100h", *([4000, -4000] * 50))
        val = novoicedays.compute_pcm16_rms(mid)
        self.assertGreater(val, 0.1)
        self.assertLess(val, 1.0)

    # --- State, history, and CLI commands ---

    def test_state_and_history_contract_and_cli(self):
        novoicedays.save_state(
            {
                "status": "error",
                "error": "boom",
                "error_code": "network",
                "stage_provider": "mistral",
            }
        )
        st = novoicedays.load_state()
        for key in (
            "status",
            "started_at",
            "stage_provider",
            "polish_preset",
            "delivery_method",
            "last_text",
            "error",
            "error_code",
            "updated_at",
        ):
            self.assertIn(key, st)

        buf = io.StringIO()
        with mock.patch("sys.stdout", buf):
            rc = novoicedays.main(["dismiss-error"])
        self.assertEqual(rc, 0)
        out = json.loads(buf.getvalue())
        self.assertEqual(out["state"]["status"], "idle")
        self.assertEqual(out["state"]["error"], "")
        self.assertEqual(out["state"]["error_code"], "none")

        # Cycle polish presets
        for expected in ("concise", "email", "code", "clean"):
            buf = io.StringIO()
            with mock.patch("sys.stdout", buf):
                rc = novoicedays.main(["cycle-polish"])
            self.assertEqual(rc, 0)
            out = json.loads(buf.getvalue())
            self.assertEqual(out["config"]["polish_preset"], expected)
            self.assertEqual(out["state"]["polish_preset"], expected)

        # Invalid JSON in set-config does not crash
        buf = io.StringIO()
        with mock.patch("sys.stdout", buf):
            rc = novoicedays.main(["set-config", "--json", "{bad-json"])
        self.assertEqual(rc, 1)
        self.assertFalse(json.loads(buf.getvalue())["ok"])

    def test_copy_and_type_text_cli_with_history_id_stdin_and_leading_dash(self):
        novoicedays.append_history("- bullet item", "mistral", "none", polish_preset="code")
        items = novoicedays.load_history()
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["polish_preset"], "code")
        item_id = items[0]["id"]

        with mock.patch.object(novoicedays, "copy_to_clipboard", return_value=(True, "wl-copy")) as m_copy:
            buf = io.StringIO()
            with mock.patch("sys.stdout", buf):
                rc = novoicedays.main(["copy-text", "--history-id", item_id])
            self.assertEqual(rc, 0)
            m_copy.assert_called_once_with("- bullet item")

        with mock.patch.object(novoicedays, "inject_text", return_value=(True, "wtype")) as m_inj:
            buf = io.StringIO()
            with mock.patch("sys.stdout", buf), mock.patch("sys.stdin", io.StringIO("- from stdin")):
                rc = novoicedays.main(["type-text", "--delay-ms", "1", "--stdin"])
            self.assertEqual(rc, 0)
            m_inj.assert_called_once_with("- from stdin", "wtype")

        with mock.patch.object(novoicedays, "copy_to_clipboard", return_value=(True, "wl-copy")) as m_copy:
            buf = io.StringIO()
            with mock.patch("sys.stdout", buf):
                rc = novoicedays.main(["copy-text", "--", "- positional dash"])
            self.assertEqual(rc, 0)
            m_copy.assert_called_once_with("- positional dash")

    def test_watch_level_streams_and_exits_when_not_recording(self):
        novoicedays.write_private_text(novoicedays.LEVEL_PATH, "0.42\n")
        states = [{"status": "recording"}, {"status": "recording"}, {"status": "idle"}]
        buf = io.StringIO()
        with (
            mock.patch.object(novoicedays, "load_state", side_effect=states),
            mock.patch.object(novoicedays.time, "sleep"),
            mock.patch("sys.stdout", buf),
        ):
            rc = novoicedays.main(["watch-level"])
        self.assertEqual(rc, 0)
        self.assertEqual(buf.getvalue().splitlines(), ["0.42", "0.42"])

    # --- HTTP client, STT, polish, and injection ---

    def test_http_json_request_retries_503_and_does_not_retry_401(self):
        err_503 = urllib.error.HTTPError("https://x", 503, "Unavailable", {}, io.BytesIO(b"busy"))
        ok_resp = _FakeHTTPResponse(b'{"text": "hello"}')
        with (
            mock.patch("urllib.request.urlopen", side_effect=[err_503, ok_resp]) as m_open,
            mock.patch.object(novoicedays.time, "sleep"),
        ):
            data = novoicedays.http_json_request("https://x", {}, b"")
        self.assertEqual(data, {"text": "hello"})
        self.assertEqual(m_open.call_count, 2)

        err_401 = urllib.error.HTTPError("https://x", 401, "Unauthorized", {}, io.BytesIO(b"bad key"))
        with mock.patch("urllib.request.urlopen", side_effect=err_401) as m_open:
            with self.assertRaises(novoicedays.APIError) as ctx:
                novoicedays.http_json_request("https://x", {}, b"")
        self.assertEqual(ctx.exception.error_code, "auth")
        self.assertEqual(m_open.call_count, 1)

    def test_null_safe_stt_and_polish_prompt_framing(self):
        with mock.patch.object(novoicedays, "http_json_request", return_value={"text": None}):
            with self.assertRaises(novoicedays.APIError):
                novoicedays.transcribe_openrouter(b"wav", "k", novoicedays.MAI, "auto", [])

        captured: dict[str, object] = {}

        def fake_http(url: str, headers: dict[str, str], body: bytes, **_kw: object) -> dict[str, object]:
            captured["url"] = url
            captured["body"] = json.loads(body.decode("utf-8"))
            return {"choices": [{"finish_reason": "stop", "message": {"content": "<transcript>Hello world.</transcript>"}}]}

        long_text = "word " * 800
        with mock.patch.object(novoicedays, "http_json_request", side_effect=fake_http):
            out = novoicedays.polish_text(
                long_text,
                "openrouter",
                "openai/gpt-4.1-mini",
                ["Omarchy"],
                {"OPENROUTER_API_KEY": "sk-test"},
                preset="concise",
            )
        self.assertEqual(out, "Hello world.")
        body = captured["body"]
        assert isinstance(body, dict)
        self.assertGreater(body["max_tokens"], 1024)
        self.assertIn("<transcript>", body["messages"][1]["content"])
        self.assertIn("</transcript>", body["messages"][1]["content"])

    def test_inject_text_timeout_and_no_partial_duplication(self):
        # Line 0 succeeds, line 1 times out -> must return False and NOT call wl-copy
        side_effects = [
            subprocess.CompletedProcess(["wtype"], 0),
            subprocess.CompletedProcess(["wtype"], 0),
            subprocess.TimeoutExpired(["wtype"], 8),
        ]
        with (
            mock.patch.object(novoicedays.shutil, "which", side_effect=lambda c: f"/usr/bin/{c}"),
            mock.patch.object(novoicedays.subprocess, "run", side_effect=side_effects),
            mock.patch.object(novoicedays, "copy_to_clipboard") as m_copy,
        ):
            ok, msg = novoicedays.inject_text("line1\nline2", paste_mode="wtype")
        self.assertFalse(ok)
        self.assertIn("timed out", msg)
        m_copy.assert_not_called()

    def test_stop_and_transcribe_polish_fallback_and_inject_error(self):
        novoicedays.save_config(
            {
                "stt_provider": "openrouter",
                "stt_model": novoicedays.MAI,
                "polish_provider": "openrouter",
                "polish_model": "openai/gpt-4.1-mini",
                "polish_preset": "email",
            }
        )
        novoicedays.ensure_private_dir(novoicedays.RUNTIME_DIR)
        novoicedays.AUDIO_PATH.write_bytes(b"RIFF" + b"\x00" * 6000)

        with (
            mock.patch.object(novoicedays, "resolve_api_keys", return_value={"OPENROUTER_API_KEY": "m-key"}),
            mock.patch.object(novoicedays, "transcribe_openrouter", return_value=("hello world", "en")),
            mock.patch.object(novoicedays, "polish_text", side_effect=novoicedays.APIError("failed", "network")),
            mock.patch.object(novoicedays, "inject_text", return_value=(False, "wtype failed")),
        ):
            res = novoicedays.stop_and_transcribe()

        self.assertFalse(res["ok"])
        self.assertEqual(res["error_code"], "inject")
        self.assertIn("polish_warning", res)
        st = novoicedays.load_state()
        self.assertEqual(st["status"], "error")
        self.assertEqual(st["error_code"], "inject")
        self.assertEqual(st["last_text"], "Hello world")
        hist = novoicedays.load_history()
        self.assertEqual(len(hist), 1)
        # Polish failed (missing DEEPSEEK_API_KEY), so history must record "none"
        self.assertEqual(hist[0]["polish"], "none")
        self.assertEqual(hist[0]["polish_preset"], "email")

    def test_stop_and_transcribe_passes_hints_and_reapplies_after_polish(self):
        novoicedays.save_config(
            {
                "stt_provider": "openrouter",
                "stt_model": novoicedays.MAI,
                "polish_provider": "openrouter",
                "polish_model": "openai/gpt-4.1-mini",
                "hints": ["nodaysidle", "No Days Idle -> nodaysidle"],
            }
        )
        novoicedays.ensure_private_dir(novoicedays.RUNTIME_DIR)
        novoicedays.AUDIO_PATH.write_bytes(b"RIFF" + b"\x00" * 6000)

        with (
            mock.patch.object(
                novoicedays,
                "resolve_api_keys",
                return_value={"OPENROUTER_API_KEY": "m-key"},
            ),
            mock.patch.object(novoicedays, "transcribe_openrouter", return_value=("nodaysidle rocks", "en")) as m_stt,
            mock.patch.object(novoicedays, "polish_text", return_value="No Days Idle rocks."),
            mock.patch.object(novoicedays, "inject_text", return_value=(True, "")),
        ):
            res = novoicedays.stop_and_transcribe()

        self.assertTrue(res["ok"], res)
        self.assertEqual(m_stt.call_args.args[4], ["nodaysidle", "No Days Idle -> nodaysidle"])
        self.assertEqual(res["text"], "nodaysidle rocks.")

    def test_resolve_api_keys_shell_sentinel_ignores_motd(self):
        fake_res = subprocess.CompletedProcess(
            ["fish"],
            0,
            stdout="Welcome to fish!\n__NOVOICEDAYS_ENV__OPENROUTER_API_KEY=secret123\n",
            stderr="",
        )
        with (
            mock.patch.dict(os.environ, {}, clear=True),
            mock.patch.object(novoicedays.shutil, "which", side_effect=lambda s: "/usr/bin/fish" if s == "fish" else None),
            mock.patch.object(novoicedays.subprocess, "run", return_value=fake_res),
        ):
            keys = novoicedays.resolve_api_keys()
        self.assertEqual(keys.get("OPENROUTER_API_KEY"), "secret123")

    def test_dismiss_error_clears_done_preserves_last_text_and_keeps_transcribing(self):
        novoicedays.save_state({"status": "done", "last_text": "hello world"})
        res = novoicedays.dismiss_error()
        self.assertTrue(res["ok"])
        st = novoicedays.load_state()
        self.assertEqual(st["status"], "idle")
        self.assertEqual(st["last_text"], "hello world")

        novoicedays.save_state({"status": "transcribing", "started_at": 42, "last_text": "hello world"})
        novoicedays.dismiss_error()
        st = novoicedays.load_state()
        self.assertEqual(st["status"], "transcribing")
        self.assertEqual(st["started_at"], 42)

    def test_stop_and_transcribe_cancel_and_new_recording_guards(self):
        novoicedays.save_config({"stt_provider": "openrouter", "stt_model": novoicedays.MAI, "polish_provider": "none"})
        novoicedays.ensure_private_dir(novoicedays.RUNTIME_DIR)

        # (i) Cancel + new recording started while STT is in flight
        novoicedays.AUDIO_PATH.write_bytes(b"RIFF" + b"\x00" * 6000)

        def stt_then_new_rec(*_args: object) -> str:
            novoicedays.save_state({"status": "recording", "started_at": 999})
            return ("stale transcript", "en")

        with (
            mock.patch.object(novoicedays, "resolve_api_keys", return_value={"OPENROUTER_API_KEY": "m-key"}),
            mock.patch.object(novoicedays, "transcribe_openrouter", side_effect=stt_then_new_rec),
            mock.patch.object(novoicedays, "inject_text") as m_inject,
            mock.patch.object(novoicedays, "_recorder_alive", return_value=True),
        ):
            res = novoicedays.stop_and_transcribe()
        self.assertTrue(res.get("cancelled"), res)
        m_inject.assert_not_called()
        self.assertEqual(novoicedays.load_history(), [])
        with mock.patch.object(novoicedays, "_recorder_alive", return_value=True):
            st = novoicedays.load_state()
        self.assertEqual(st["status"], "recording")
        self.assertEqual(st["started_at"], 999)

        # (ii) Cancel to idle while STT is in flight, then STT raises APIError
        novoicedays.save_state({"status": "idle", "started_at": 0})
        novoicedays.AUDIO_PATH.write_bytes(b"RIFF" + b"\x00" * 6000)

        def stt_cancel_then_fail(*_args: object) -> str:
            novoicedays.save_state({"status": "idle", "started_at": 0})
            raise novoicedays.APIError("boom", "network")

        with (
            mock.patch.object(novoicedays, "resolve_api_keys", return_value={"OPENROUTER_API_KEY": "m-key"}),
            mock.patch.object(novoicedays, "transcribe_openrouter", side_effect=stt_cancel_then_fail),
            mock.patch.object(novoicedays, "send_notification") as m_notify,
        ):
            res = novoicedays.stop_and_transcribe()
        self.assertTrue(res.get("cancelled"), res)
        self.assertEqual(novoicedays.load_state()["status"], "idle")
        m_notify.assert_not_called()

        # (iii) Plain APIError with no cancel still yields status "error"
        novoicedays.AUDIO_PATH.write_bytes(b"RIFF" + b"\x00" * 6000)
        with (
            mock.patch.object(novoicedays, "resolve_api_keys", return_value={"OPENROUTER_API_KEY": "m-key"}),
            mock.patch.object(
                novoicedays, "transcribe_openrouter", side_effect=novoicedays.APIError("boom", "network")
            ),
        ):
            res = novoicedays.stop_and_transcribe()
        self.assertFalse(res["ok"])
        self.assertEqual(novoicedays.load_state()["status"], "error")

    def test_history_lock_serializes_and_roundtrips(self):
        novoicedays.append_history("first", "openrouter", "none")
        novoicedays.append_history("second", "openrouter", "none")
        items = novoicedays.load_history()
        self.assertEqual(len(items), 2)
        target_id = items[0]["id"]

        novoicedays.ensure_private_dir(novoicedays.RUNTIME_DIR)
        lock_fd = os.open(novoicedays.RUNTIME_DIR / "history.lock", os.O_RDWR | os.O_CREAT, 0o600)
        done = threading.Event()
        try:
            fcntl.flock(lock_fd, fcntl.LOCK_EX)

            def _worker() -> None:
                novoicedays.delete_history_item(target_id)
                done.set()

            t = threading.Thread(target=_worker)
            t.start()
            self.assertFalse(done.wait(timeout=0.15))
        finally:
            fcntl.flock(lock_fd, fcntl.LOCK_UN)
            os.close(lock_fd)
        self.assertTrue(done.wait(timeout=2.0))
        t.join(timeout=2.0)
        self.assertEqual(len(novoicedays.load_history()), 1)

        novoicedays.clear_history()
        self.assertEqual(novoicedays.load_history(), [])

    def test_http_json_request_retries_remote_disconnected_and_maps_oserror(self):
        ok_resp = _FakeHTTPResponse(b'{"text": "ok"}')
        with (
            mock.patch(
                "urllib.request.urlopen",
                side_effect=[http.client.RemoteDisconnected("closed"), ok_resp],
            ) as m_open,
            mock.patch.object(novoicedays.time, "sleep"),
        ):
            data = novoicedays.http_json_request("https://x", {}, b"")
        self.assertEqual(data, {"text": "ok"})
        self.assertEqual(m_open.call_count, 2)

        with (
            mock.patch("urllib.request.urlopen", side_effect=ConnectionResetError("reset")) as m_open,
            mock.patch.object(novoicedays.time, "sleep"),
        ):
            with self.assertRaises(novoicedays.APIError) as ctx:
                novoicedays.http_json_request("https://x", {}, b"")
        self.assertEqual(ctx.exception.error_code, "network")
        self.assertEqual(m_open.call_count, 2)

    def test_recorder_helper_escalates_sigterm_to_child(self):
        repo_dir = str(Path(__file__).resolve().parent.parent)
        out_wav = self.tmp / "runtime" / "rec.wav"
        lvl_file = self.tmp / "runtime" / "level"
        ready_file = self.tmp / "runtime" / "ready"
        child_code = (
            f"import pathlib, signal, sys, time; "
            f"signal.signal(signal.SIGINT, signal.SIG_IGN); "
            f"pathlib.Path({str(ready_file)!r}).write_text('1'); "
            "sys.stdout.buffer.write(bytes(3200)); sys.stdout.buffer.flush(); time.sleep(30)"
        )
        helper_code = (
            f"import pathlib, sys; sys.path.insert(0, {repo_dir!r}); import novoicedays; "
            f"novoicedays.find_raw_recorder_cmd = lambda: [sys.executable, '-c', {child_code!r}]; "
            f"sys.exit(novoicedays.run_recorder_helper(pathlib.Path({str(out_wav)!r}), pathlib.Path({str(lvl_file)!r})))"
        )
        proc = subprocess.Popen([sys.executable, "-c", helper_code])
        try:
            deadline = time.monotonic() + 2.0
            while not ready_file.exists() and time.monotonic() < deadline:
                time.sleep(0.02)
            self.assertTrue(ready_file.exists(), "recorder child did not start")
            proc.send_signal(signal.SIGINT)
            time.sleep(0.1)
            proc.send_signal(signal.SIGTERM)
            rc = proc.wait(timeout=2.0)
            self.assertEqual(rc, 0)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=2.0)

    def test_cli_filesystem_errors_return_json(self):
        novoicedays.HYPR_BINDINGS_PATH.parent.mkdir(parents=True, exist_ok=True)
        bad_bytes = b"\xff\xfe\xff"
        novoicedays.HYPR_BINDINGS_PATH.write_bytes(bad_bytes)
        buf = io.StringIO()
        with mock.patch("sys.stdout", buf):
            rc = novoicedays.main(["set-hotkey", "ALT + D"])
        self.assertEqual(rc, 1)
        parsed = json.loads(buf.getvalue())
        self.assertFalse(parsed["ok"])
        self.assertTrue(parsed.get("error"))
        self.assertEqual(novoicedays.HYPR_BINDINGS_PATH.read_bytes(), bad_bytes)

        for argv, target in (
            (["set-hotkey", "ALT + D"], "apply_hypr_hotkey"),
            (["delete-history", "abc"], "delete_history_item"),
            (["clear-history"], "clear_history"),
            (["set-config", "--json", "{\"language\": \"en\"}"], "save_config"),
        ):
            buf = io.StringIO()
            with (
                mock.patch.object(novoicedays, target, side_effect=PermissionError("denied")),
                mock.patch("sys.stdout", buf),
            ):
                rc = novoicedays.main(argv)
            self.assertEqual(rc, 1, argv)
            parsed = json.loads(buf.getvalue())
            self.assertFalse(parsed["ok"], argv)
            self.assertIn("denied", parsed.get("error", ""), argv)


if __name__ == "__main__":
    unittest.main()
