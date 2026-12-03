import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import novoicedays


class NovoiceDaysTests(unittest.TestCase):
    def test_voice_commands_punctuation(self):
        raw = "hello world comma how are you question mark new line i am fine period"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "Hello world, how are you?\nI am fine.")

    def test_voice_commands_undo(self):
        raw = "first sentence. bad sentence scratch that second sentence period"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "First sentence. Second sentence.")

    def test_voice_commands_delete_last_word(self):
        raw = "send to bob delete last word alice period"
        out = novoicedays.apply_voice_commands(raw)
        self.assertEqual(out, "Send to alice.")

    def test_hints_replacement_and_casing(self):
        hints = ["Omarchy", "Quickshell", "no voice days -> NovoiceDays"]
        out = novoicedays.apply_hints("I use omarchy with quickshell and no voice days", hints)
        self.assertEqual(out, "I use Omarchy with Quickshell and NovoiceDays")

    def test_neutralize_markup(self):
        malicious = '<img src="https://example.invalid/x">hello<b>'
        safe = novoicedays.neutralize_markup(malicious)
        self.assertNotIn("<", safe)
        self.assertNotIn(">", safe)

    def test_validate_hotkey(self):
        self.assertEqual(novoicedays.validate_hotkey("  SUPER  +  D "), "SUPER + D")
        with self.assertRaises(ValueError):
            novoicedays.validate_hotkey('SUPER + D"); os.execute("id')
        with self.assertRaises(ValueError):
            novoicedays.validate_hotkey("")


if __name__ == "__main__":
    unittest.main()
