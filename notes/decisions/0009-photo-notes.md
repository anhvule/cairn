# 0009: A photo note is saved as an image first, and OCR runs afterwards

**Date:** 2026-12-15 · **Status:** accepted

## Context

Photo and document notes ([#9](https://github.com/anhvule/cairn/issues/9)) must save immediately, keep the original image, and extract searchable text on the device. The recognizer is injected like the language model ([0004](0004-testing-the-language-model.md)).

## Decision

- **The file is the source.** Library picks and scans go through `capture(image:)`: copy the image, save the note, run Vision OCR afterwards. A note still waiting when the app closes is read at the next launch.
- **A correction wins.** Text the person has written is never replaced by OCR, and Enrichment runs again from it.
- **The recognizer is injected as a closure.** Unit tests use a stand-in; the real `VNRecognizeTextRequest` runs on a phone with a rendered fixture image.

## Consequences

- Opening this build on a phone moves the note store to schema 4 (images on top of voice notes in schema 3). Older builds can't open it afterwards.
- Document scans use only the first page for now; multi-page scans can be a follow-up.