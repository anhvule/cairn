# 0008: A voice note is saved as audio first, and transcribed from the file

**Date:** 2026-12-11 · **Status:** accepted

## Context
Voice notes ([#8](https://github.com/anhvule/cairn/issues/8)) must be saved the moment recording stops, show words while the person speaks, and work offline. The simulator has no `SpeechTranscriber`.

## Options
For the saved transcript: keep what the live transcriber produced; or transcribe the finished file.
For testing: no seam, so nothing around transcription runs off the phone; or inject the transcriber.

## Decision
- **The file is the source.** Recordings and imports go through the same `capture(audio:)`: copy the audio, save the note, transcribe afterwards. A note still waiting when the app closes is transcribed at the next launch. Live words are for watching only.
- **A correction wins.** Text the person has written is never replaced by a transcript, and Enrichment runs again from it.
- **No guessing the language.** The transcriber uses the phone's first preferred language. If it has no model for it, the note says so; it never falls back to English.
- **The transcriber is injected as a closure**, as availability is ([0004](0004-testing-the-language-model.md)). The spec names the Embedder as the only Cairn-defined seam and says speech is not faked: the stand-in only drives saving and queueing, never judges a transcript. The real transcriber is tested on a phone with a clip synthesized by macOS `say`, not a human recording.

## Consequences
- A recording is transcribed twice, live and from the file, so the saved words can differ slightly from the ones shown.
- Each language needs its model downloaded once. Until then, offline capture saves the audio and transcribes later.
- A recording is lost if the app is killed before it is stopped.
- The store moves to schema version 3. An older build can't open it afterwards.
