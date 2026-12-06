<p align="center">
  <img src="assets/logo.svg" width="96" height="96" alt="NovoiceDays Logo" />
</p>

<h1 align="center">NovoiceDays</h1>

<p align="center">
  Private, local-first, system-wide push-to-talk dictation for <strong>Omarchy</strong> (<code>Quickshell</code> + <code>Hyprland</code>).
</p>

<p align="center">
  <a href="https://github.com/nodaysidle/novoicedays/releases/latest"><img src="https://img.shields.io/github/v/release/nodaysidle/novoicedays?style=flat-square&color=8be02c" alt="Latest Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Omarchy-Bar%20Widget-181c28?style=flat-square" alt="Omarchy Plugin" />
  <img src="https://img.shields.io/badge/Python-stdlib%20only-3776AB?style=flat-square" alt="Python stdlib only" />
</p>

---

Hold your shortcut, speak, release, and your words appear directly in whatever app you are typing in.

## Highlights

- **System-wide push-to-talk**: Uses Hyprland `bind_hold` (`ALT + D` by default, configurable from the UI) and `wtype` / clipboard injection to type into any focused Wayland window.
- **Calm, non-distracting floating pill**: Low-profile, bar-edge-aware `OverlayWindow` pill (`WlrKeyboardFocus.None`) with real-time RMS-reactive waveform metering, muted-mic detection, traveling dots while transcribing, breathing sparkle while polishing, and brief `Typed` / `Copied` or error confirmations.
- **Custom `AV` bar monogram**: Compact geometric `AV` icon in your active Omarchy theme's accent color (`Commons.Color.accent`), with a subtle polish-active indicator dot and setup badge. Supports horizontal and vertical bars as well as multi-monitor setups.
- **Low-latency Speech-to-Text**:
  - **Mistral**: `voxtral-mini-latest` (default), `voxtral-small-latest`
  - **Deepgram**: `nova-3`, `nova-2`
- **Quick AI Polishing & Presets**:
  - Switch providers (`Off`, `DeepSeek`, `Anthropic`) and prompt presets (`Clean`, `Concise`, `Email`, `Code`) directly from the always-visible strip at the top of the popup.
  - **DeepSeek**: `deepseek-chat`
  - **Anthropic**: `claude-haiku-4-5-20251001`, `claude-sonnet-4-5-20250929`
- **Voice commands**: Spoken punctuation (`period`, `comma`, `new line`, `new paragraph`, `question mark`, `exclamation mark`, `colon`, `semicolon`, `open quote`, `close quote`, `em dash`) and editing (`scratch that`, `delete last word`, `clear all`), with an in-popup collapsible cheat sheet.
- **Spelling & phrase hints**: Custom names, jargon, and `wrong -> Right` replacements passed to Deepgram keyterms and LLM polishing.
- **Local-first privacy**:
  - Temporary 16kHz mono WAV recordings are deleted immediately after transcription.
  - API keys are read from your shell environment (`MISTRAL_API_KEY`, `DEEPGRAM_API_KEY`, `ANTHROPIC_API_KEY`, `DEEPSEEK_API_KEY`) and never written to disk.
  - Local transcript history (`~/.local/share/novoicedays/history.json`, `0600`) can be disabled or cleared anytime, with 1-click re-type and copy actions.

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
- Shell API keys: `MISTRAL_API_KEY` or `DEEPGRAM_API_KEY` for STT; optional `DEEPSEEK_API_KEY` or `ANTHROPIC_API_KEY` for polishing.

## Usage

| Action | Control |
| :--- | :--- |
| **Push-to-talk** | Hold **`ALT + D`** and release (configurable in **Hotkey & Keys**) |
| **Open popup** | **Left-click** the `AV` icon in the bar |
| **Start / Stop dictation** | **Right-click** the `AV` icon in the bar |
| **Switch popup tabs** | Press **`1`** (History), **`2`** (Pipeline), or **`3`** (Hotkey & Keys) |
| **Dismiss popup / Cancel recording** | Press **`Esc`** inside the popup |

### Shell IPC (`qs ipc`)

`BarWidget.qml` registers the `arch.novoicedays` IPC target with: `toggle`, `cancel`, `cyclePolish`, `pasteLast`, `open`, `close`, and `refreshState`.

## Project Structure

```text
novoicedays/
├── assets/
│   └── logo.svg                 # Geometric AV monogram icon
├── components/
│   ├── AvMonogram.qml           # Reusable Canvas AV mark + status badges
│   ├── SpeakingPill.qml         # Calm RMS-reactive OverlayWindow pill
│   ├── QuickPolishStrip.qml     # Always-visible Polish provider + preset strip
│   ├── StatusBanner.qml         # Actionable setup & dismissible error banners
│   ├── HistoryTab.qml           # Deduplicated history ListView (Type / Copy / Delete)
│   ├── PipelineTab.qml          # STT, Polish model, language, voice commands & hints
│   └── HotkeyKeysTab.qml        # Hotkey presets, injection mode & key diagnostics
├── i18n/
│   └── en.json                  # UI translation catalog
├── tests/
│   └── test_novoicedays.py      # Unit tests
├── BarWidget.qml                # Bar widget orchestrator, IPC & popup host
├── novoicedays.py               # Audio capture, RMS metering, STT, polish & typing
├── manifest.json                # Omarchy plugin manifest (arch.novoicedays)
└── LICENSE                      # MIT License
```

## Testing

```bash
python3 -m unittest discover -s tests -v
omarchy plugin validate .
```

## License

[MIT](LICENSE)
