import io
import json
import os
import stat
import struct
import subprocess
import sys
import tempfile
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

    # --- Config & model migration ---

    def test_config_defaults_migration_and_validation(self):
        cfg = novoicedays.load_config()
        self.assertEqual(cfg["hotkey"], "ALT + D")
        self.assertEqual(cfg["stt_provider"], "mistral")
        self.assertEqual(cfg["stt_model"], "voxtral-mini-latest")
        self.assertEqual(cfg["polish_preset"], "clean")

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
        self.assertEqual(migrated["stt_model"], "voxtral-mini-latest")
        self.assertEqual(migrated["polish_model"], "claude-haiku-4-5-20251001")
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
        with mock.patch.object(novoicedays, "http_json_request", return_value={"results": None}):
            self.assertEqual(novoicedays.transcribe_deepgram(b"wav", "k", "nova-3", "auto", []), "")
        with mock.patch.object(novoicedays, "http_json_request", return_value={"text": None}):
            self.assertEqual(novoicedays.transcribe_mistral(b"wav", "k", "voxtral-mini-latest", "auto"), "")

        captured: dict[str, object] = {}

        def fake_http(url: str, headers: dict[str, str], body: bytes, **_kw: object) -> dict[str, object]:
            captured["url"] = url
            captured["body"] = json.loads(body.decode("utf-8"))
            return {"content": [{"type": "text", "text": "<transcript>Hello world.</transcript>"}]}

        long_text = "word " * 800
        with mock.patch.object(novoicedays, "http_json_request", side_effect=fake_http):
            out = novoicedays.polish_text(
                long_text,
                "anthropic",
                "claude-haiku-4-5-20251001",
                ["Omarchy"],
                {"ANTHROPIC_API_KEY": "sk-test"},
                preset="concise",
            )
        self.assertEqual(out, "Hello world.")
        body = captured["body"]
        assert isinstance(body, dict)
        self.assertGreater(body["max_tokens"], 1024)
        self.assertIn("<transcript>", body["messages"][0]["content"])
        self.assertIn("</transcript>", body["messages"][0]["content"])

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
                "stt_provider": "mistral",
                "stt_model": "voxtral-mini-latest",
                "polish_provider": "deepseek",
                "polish_model": "deepseek-chat",
                "polish_preset": "email",
            }
        )
        novoicedays.ensure_private_dir(novoicedays.RUNTIME_DIR)
        novoicedays.AUDIO_PATH.write_bytes(b"RIFF" + b"\x00" * 6000)

        with (
            mock.patch.object(novoicedays, "resolve_api_keys", return_value={"MISTRAL_API_KEY": "m-key"}),
            mock.patch.object(novoicedays, "transcribe_mistral", return_value="hello world"),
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

    def test_resolve_api_keys_shell_sentinel_ignores_motd(self):
        fake_res = subprocess.CompletedProcess(
            ["fish"],
            0,
            stdout="Welcome to fish!\n__NOVOICEDAYS_ENV__MISTRAL_API_KEY=secret123\n",
            stderr="",
        )
        with (
            mock.patch.dict(os.environ, {}, clear=True),
            mock.patch.object(novoicedays.shutil, "which", side_effect=lambda s: "/usr/bin/fish" if s == "fish" else None),
            mock.patch.object(novoicedays.subprocess, "run", return_value=fake_res),
        ):
            keys = novoicedays.resolve_api_keys()
        self.assertEqual(keys.get("MISTRAL_API_KEY"), "secret123")


if __name__ == "__main__":
    unittest.main()
