---
title: Use MAI for multilingual Auto and keep model changes manual
author: Nodaysidle
date: 2026-12-25
branch: main
id: l-d9167ae2
scope: repo
status: active
src: agent
touches:
  - novoicedays.py
  - BarWidget.qml
---

## Decided
Default to microsoft/mai-transcribe-2.5 through OpenRouter because transcribe_openrouter recognized synthetic Italian, Slovenian and English test clips in Auto mode. Only send preferred terms from bias_terms for recognition and keep local replacements.
## Tried and ruled out
The prior Deepgram implementation omitted language in Auto, which defaulted to English. On the synthetic Slovenian clip Scribe v3 reported Serbian in Auto and Nemotron returned unrelated English. Keep these as explicit choices rather than automatic fallbacks. This single sample does not predict accent accuracy.
## Watch out
A successful shell reloadPlugins call left the old widget running on the symlinked checkout. Check omarchy-shell arch.novoicedays status and restart the shell if stale. Use synthetic clips with a separate HOME and Wayland session for typing tests.
