<p align="center">
  <img src="assets/logo.svg" width="96" height="96" alt="NovoiceDays Logo" />
</p>

<h1 align="center">NovoiceDays</h1>

<p align="center">
  Private, local-first, system-wide push-to-talk dictation for <strong>Omarchy</strong> (<code>Quickshell</code> + <code>Hyprland</code>).
</p>

<p align="center">
  <a href="https://github.com/nodaysidle/novoicedays/releases/latest"><img src="https://img.shields.io/github/v/release/nodaysidle/novoicedays?style=flat-square&color=8be02c" alt="Latest Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/nodaysidle/novoicedays?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Omarchy-Bar%20Widget-181c28?style=flat-square" alt="Omarchy Plugin" />
  <img src="https://img.shields.io/badge/Python-stdlib%20only-3776AB?style=flat-square" alt="Python stdlib only" />
</p>

---

Hold your shortcut, speak, release, and your words appear directly in whatever app you are typing in.

## Highlights

- **System-wide push-to-talk**: Uses Hyprland `bind_hold` (`ALT + D` by default, configurable from the UI) and `wtype` / clipboard injection to type into any focused Wayland window.
- **60fps floating speaking pill**: Non-focus-stealing `OverlayWindow` pill centered below the bar with smooth, muted accent-colored wave bars while speaking.
- **Custom `AV` bar monogram**: Compact geometric `AV` icon in your active Omarchy theme's accent color (`Commons.Color.accent`).
- **Low-latency Speech-to-Text**:
  - **Mistral**: `voxtral-mini-transcribe-3-0` (default, ~400 ms), `voxtral-mini-latest`, `voxtral-small-transcribe-3-0`
  - **Deepgram**: `nova-3`, `nova-2`
- **Optional AI polishing**:
  - **Anthropic**: `claude-haiku-5-5`, `claude-sonnet-5-5`
  - **DeepSeek**: `deepseek-chat`
  - **Off**: Instant raw + voice-command output
- **Voice commands**: Spoken punctuation (`period`, `comma`, `new line`, `new paragraph`, `question mark`, `exclamation mark`, `colon`, `semicolon`, `open quote`, `close quote`, `em dash`) and editing (`scratch that`, `delete last word`, `clear all`).
- **Spelling & phrase hints**: Custom names, jargon, and `wrong -> Right` replacements passed to Deepgram keyterms and LLM polishing.
- **Local-first privacy**:
  - Temporary 16kHz mono WAV recordings are deleted immediately after transcription.
  - API keys are read from your shell environment (`MISTRAL_API_KEY`, `DEEPGRAM_API_KEY`, `ANTHROPIC_API_KEY`, `DEEPSEEK_API_KEY`) and never written to disk.
  - Local transcript history (`~/.local/share/novoicedays/history.json`, `0600`) can be disabled or cleared anytime.

## Download & Install

### Option 1: Omarchy CLI (Recommended)

```bash
omarchy plugin add https://github.com/nodaysidle/novoicedays --enable
omarchy bar put arch.novoicedays --section right
omarchy-restart-shell
```

### Option 2: Download Release Archive

Grab the latest release tarball from the [**Releases page**](https://github.com/nodaysidle/novoicedays/releases/latest):

```bash
curl -LO https://github.com/nodaysidle/novoicedays/releases/download/v1.0.0/novoicedays-v1.0.0.tar.gz
mkdir -p ~/.config/omarchy/plugins/arch.novoicedays
tar -xzf novoicedays-v1.0.0.tar.gz -C ~/.config/omarchy/plugins/arch.novoicedays
omarchy plugin validate ~/.config/omarchy/plugins/arch.novoicedays
omarchy plugin enable arch.novoicedays
omarchy bar put arch.novoicedays --section right
omarchy-restart-shell
```

## Requirements

- **Omarchy** (`omarchy-shell`) + **Hyprland**
- `pw-record` (PipeWire; falls back to `parecord` or `arecord`)
- `wtype` (falls back to `wl-copy`)
- `python3` (standard library only, zero external packages)
- Shell API keys: `MISTRAL_API_KEY` or `DEEPGRAM_API_KEY` for STT; optional `ANTHROPIC_API_KEY` or `DEEPSEEK_API_KEY` for polishing.

## Usage

| Action | Control |
| :--- | :--- |
| **Push-to-talk** | Hold **`Option + D`** (`ALT + D`) and release (configurable in **Hotkey & Keys**) |
| **Open popup** | **Left-click** the `AV` icon in the bar |
| **Click-to-dictate** | **Right-click** the `AV` icon in the bar |

## Project Structure

```text
novoicedays/
├── assets/
│   └── logo.svg             # Geometric AV monogram icon
├── i18n/
│   └── en.json              # UI translation catalog
├── tests/
│   └── test_novoicedays.py  # Unit tests (voice commands, hints, markup, hotkeys)
├── BarWidget.qml            # Bar widget, 60fps floating wave pill, and popup UI
├── novoicedays.py           # Audio capture, STT, polishing, typing, and Hyprland bindings
├── manifest.json            # Omarchy plugin manifest (arch.novoicedays)
└── LICENSE                  # MIT License
```

## Testing

```bash
python3 -m unittest discover -s tests -v
omarchy plugin validate .
```

## License

[MIT](LICENSE)
