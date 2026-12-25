<p align="center">
  <img src="assets/logo.svg" width="96" height="96" alt="NovoiceDays Logo" />
</p>

<h1 align="center">NovoiceDays</h1>

<p align="center">
  OpenRouter-powered, system-wide push-to-talk dictation for <strong>Omarchy</strong> (<code>Quickshell</code> + <code>Hyprland</code>).
</p>

<p align="center">
  <a href="https://github.com/nodaysidle/novoicedays/releases/latest"><img src="https://img.shields.io/github/v/release/nodaysidle/novoicedays?style=flat-square&color=8be02c" alt="Latest Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/Omarchy-Bar%20Widget-181c28?style=flat-square" alt="Omarchy Plugin" />
  <img src="https://img.shields.io/badge/Python-stdlib%20only-3776AB?style=flat-square" alt="Python stdlib only" />
</p>

---

Hold your shortcut, speak, release, and your words appear directly in whatever app you are typing in.

<p align="center">
  <img src="assets/screenshots/history.png" width="46%" align="top" alt="History showing Slovenian, Italian and English sample transcripts" />
  <img src="assets/screenshots/correction.png" width="46%" align="top" alt="Remembering a spelling correction in Vocabulary" />
</p>

> **Upgrading from v1?** Export `OPENROUTER_API_KEY` in your shell. NovoiceDays now uses OpenRouter for all transcription and optional AI Polish. Existing vocabulary and history stay local. Preferred terms accompany audio requests.

## Transcription

NovoiceDays sends each finished recording to OpenRouter’s speech-to-text endpoint. Hold **Alt + D** to dictate, release to type, or press **Escape** while holding to discard. The floating waveform shows a manually selected language, warns about silence, and confirms delivery.

| Model | OpenRouter ID | Approximate cost per audio hour |
| --- | --- | --- |
| Microsoft MAI Transcribe 2.5 (default) | `microsoft/mai-transcribe-2.5` | $0.10 |
| ElevenLabs Scribe v3 | `elevenlabs/scribe-v3` | $0.20 |
| NVIDIA Nemotron 3.5 Transcribe | `nvidia/nemotron-3.5-transcribe` | $0.06 |

The popup shows estimates. Check [OpenRouter](https://openrouter.ai/collections/speech-to-text-models/) for current rates. Model changes are manual. Older Mistral and Deepgram settings migrate to MAI. No secondary speech service receives a failed request.

Select **Auto** for multilingual recognition or pin **EN**, **IT** or **SL**. MAI defaults to Clean to remove fillers. Choose Verbatim in Settings to keep them. Voice commands and spelling corrections are separate processing steps.

## Popup

- **History** shows time, language when available, model, and word count. Click a transcript to expand it. Copy, type again, delete, or select **Correct**. Highlight a word in the original or enter it, supply the preferred spelling, then choose **Remember**. This changes that history entry and future dictation. Previously typed text in other apps stays as it was.
- **Vocabulary** manages up to 256 spellings and corrections. Leave the first field blank for a preferred spelling. A rule like `Omarky -> Omarchy` also replaces the misheard phrase locally.
- **Settings** includes voice commands in English, Italian and Slovenian, shortcut presets, text delivery, retry, history and key status. Optional AI Polish uses GPT-4.1 mini on OpenRouter and defaults to Off. It adds a separately billed text request. If polish fails, the original transcription is delivered.

## Privacy and storage

- The backend reads `OPENROUTER_API_KEY` from the process or interactive shell. The widget receives only a presence flag. Audio and preferred terms go to the selected model through OpenRouter. Enabling AI Polish also sends transcript text and vocabulary for polishing.
- The 16 kHz mono WAV is removed from the runtime directory before the request. **Keep failed audio** is off by default. When enabled, a failed clip is kept privately for 60 seconds. Retry uses the current model. Cancel, dismiss, disabling retry or starting a new recording removes the clip.
- Settings live in `~/.config/novoicedays/config.json`. Local history holds up to 50 entries in `~/.local/share/novoicedays/history.json`. Disabling history stops new entries. Use Clear to delete existing ones. Runtime status includes the latest text.

## Download & Install

### Omarchy CLI

```bash
omarchy plugin add https://github.com/nodaysidle/novoicedays --enable
omarchy bar put arch.novoicedays --section right
omarchy-restart-shell
```

### Release archive

Download [novoicedays-v2.0.0.tar.gz](https://github.com/nodaysidle/novoicedays/releases/download/v2.0.0/novoicedays-v2.0.0.tar.gz) and extract it directly into an empty `~/.config/omarchy/plugins/arch.novoicedays/` directory. Enable it with `omarchy plugin enable arch.novoicedays` and add it to the bar with `omarchy bar put arch.novoicedays --section right`.

### Upgrading and setting the hotkey

For a CLI installation, run `omarchy plugin update arch.novoicedays`. For a symlinked checkout, update the checkout directly. Restart the shell with `omarchy restart shell` if the old popup persists.

Open the AV widget, go to **Settings**, and click **Apply** beside the shortcut to install or refresh the managed hotkey block in `~/.config/hypr/bindings.lua`.

## Requirements

- **Omarchy** (`omarchy-shell`) + **Hyprland**
- `pw-record` (PipeWire; falls back to `parecord` or `arecord`)
- `wtype` (falls back to `wl-copy`)
- `python3` (standard library only, zero external packages)
- Export `OPENROUTER_API_KEY` in your shell and click **Re-check** in Settings.

## Usage

| Action | Control |
| :--- | :--- |
| **Push-to-talk** | Hold **`ALT + D`** and release (configurable in **Settings**) |
| **Open popup** | **Left-click** the `AV` icon in the bar |
| **Start / Stop dictation** | **Right-click** the `AV` icon in the bar |
| **Switch popup tabs** | Press **`1`** (History), **`2`** (Vocabulary), or **`3`** (Settings) |
| **Dismiss popup / Cancel recording** | Press **`Esc`** inside the popup |

### Shell IPC (`qs ipc`)

`BarWidget.qml` registers the `arch.novoicedays` IPC target with `status`, `toggle`, `cancel`, `cyclePolish`, `pasteLast`, `open`, `close`, and `refreshState`.

## Testing

```bash
python3 -m unittest discover -s tests -v
omarchy plugin validate .
```

## License

[MIT](LICENSE)
