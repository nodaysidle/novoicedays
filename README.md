# NovoiceDays

A private, local-first, system-wide push-to-talk dictation plugin for the **Omarchy** shell (`Quickshell` + `Hyprland`).

Hold your shortcut, speak, release, and your words appear directly in whatever app you are typing in.

## Features

- **System-wide push-to-talk**: Uses Hyprland `bind_hold` (`ALT + D` by default, customizable from the UI) and `wtype` / clipboard injection to type into any focused Wayland window.
- **Minimal floating speaking pill**: Non-focus-stealing `OverlayWindow` pill below the bar with 60fps thin accent-colored waveform bars while speaking.
- **Custom AV bar monogram**: Geometric `AV` logo in your active Omarchy theme's accent color (`Commons.Color.accent`).
- **Low-latency Speech-to-Text**:
  - **Mistral**: `voxtral-mini-transcribe-3-0` (default, ~400ms), `voxtral-mini-latest`, `voxtral-small-transcribe-3-0`
  - **Deepgram**: `nova-3`, `nova-2`
- **Optional AI polishing**:
  - **Anthropic**: `claude-haiku-5-5`, `claude-sonnet-5-5`
  - **DeepSeek**: `deepseek-chat`
  - Or **Off** for raw + voice-command output.
- **Voice commands**: Spoken punctuation (`period`, `comma`, `new line`, `new paragraph`, `question mark`, `exclamation mark`, `colon`, `semicolon`, `open quote`, `close quote`, `em dash`) and editing (`scratch that`, `delete last word`, `clear all`).
- **Spelling & phrase hints**: Custom vocabulary, jargon, and `wrong -> Right` replacements passed to Deepgram keyterms and LLM polishing.
- **Local-first privacy**:
  - Temporary 16kHz mono WAV audio is deleted immediately after transcription.
  - API keys are read from your shell environment (`MISTRAL_API_KEY`, `DEEPGRAM_API_KEY`, `ANTHROPIC_API_KEY`, `DEEPSEEK_API_KEY`) and never written to disk.
  - Local transcript history (`~/.local/share/novoicedays/history.json`, `0600`) can be toggled off or cleared anytime.

## Requirements

- Omarchy shell (`omarchy-shell`) + Hyprland
- `pw-record` (PipeWire; falls back to `parecord` / `arecord`)
- `wtype` (falls back to `wl-copy`)
- `python3` (standard library only, zero external pip dependencies)
- At least one STT key in your shell (`MISTRAL_API_KEY` or `DEEPGRAM_API_KEY`), plus optional `ANTHROPIC_API_KEY` / `DEEPSEEK_API_KEY` for polishing.

## Install & Enable

```bash
ln -s /home/arch/dev/nodaysidle/novoicedays ~/.config/omarchy/plugins/arch.novoicedays
omarchy plugin validate ~/.config/omarchy/plugins/arch.novoicedays
omarchy plugin enable arch.novoicedays
omarchy bar put arch.novoicedays --section right
omarchy-restart-shell
```

## Usage

- **Hold `Option + D` (`ALT + D`)** (or your configured shortcut) to speak; release to transcribe and type into the active window.
- **Left-click** the `AV` icon in the bar to open **History**, **Models & Hints**, or **Hotkey & Keys**.
- **Right-click** the `AV` icon to toggle dictation with the mouse.

## Files

- `manifest.json` — Omarchy bar-widget plugin manifest (`arch.novoicedays`)
- `BarWidget.qml` — `AV` bar widget, 60fps floating wave pill, and tabbed popup UI
- `novoicedays.py` — Recording, STT, voice commands, phrase hints, polishing, typing, and Hyprland hotkey manager
- `i18n/en.json` — UI strings
- `tests/test_novoicedays.py` — Unit tests for voice commands, hints, markup neutralization, and hotkey validation

## Testing

```bash
python3 -m unittest discover -s tests -v
omarchy plugin validate ~/.config/omarchy/plugins/arch.novoicedays
```
