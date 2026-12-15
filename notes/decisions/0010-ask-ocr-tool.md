# 0010: Ask gives the model Vision OCR through `OCRTool`

**Date:** 2026-12-15 · **Status:** accepted

## Context

Issue [#10](https://github.com/anhvule/cairn/issues/10): questions about photo notes should read the image, not only stored OCR text.

## Decision

- Register a Cairn `NoteOCRTool` named **`OCRTool`** beside `lookUpNotes` in every Ask session.
- The tool runs the injected recognizer (default `OCR.onDevice`) on the note's saved image file.
- Lookup entries say when a note is a photo so the model knows to call the tool.

## Consequences

- Image prompt `Attachment` for AFM 3 Core remains unchecked; see PLAN.md "Facts to check yourself".