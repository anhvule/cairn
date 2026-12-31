# Note content stays on device (code review)

Engineering note for [#20](https://github.com/anhvule/cairn/issues/20). This is a **static read of the Cairn repo**, not packet capture on a device. Confirm behaviour on a phone with your own network trace if you need runtime proof.

## Capture

| Path | Where | Network |
|------|--------|---------|
| Text | `CairnEngine.capture(text:)` → SwiftData `NoteRecord` on disk or in memory | Local store only |
| Audio | `CairnEngine.capture(audio:)` copies into app `Audio/` directory, `Transcription.onDevice` | Local files + on-device Speech stack |
| Image | `CairnEngine.capture(image:)` copies into `Images/`, `OCR.onDevice` via Vision | Local files + on-device Vision |

## Search

| Path | Where | Network |
|------|--------|---------|
| Semantic + keyword | `CairnEngine.search` → `SearchIndex` with `NLEmbedder` / `NLContextualEmbedding`, or `CoreAIEmbedder` with a model file copied to the phone | Vectors in SwiftData; no query URL in app code |
| Ask retrieval pack | `AskRetrieval.pack` calls the same `search` closure | Same as search |

## Ask

| Path | Where | Network |
|------|--------|---------|
| Answer stream | `CairnEngine.ask` → `AskRetrieval.pack` → `answerStream` → `LanguageModelSession` | Apple's on-device model, or the MLX model running inside the app; both on the device |
| Photo text in Ask | `NoteOCRTool` → engine's `recognize` (Vision on local image URL) | Local image file |

The app target has **no** `URLSession` or HTTP client usage in production sources. Since [#16](https://github.com/anhvule/cairn/issues/16) it links swift-transformers for the MLX model's tokenizer, and that package brings HTTP code for downloading models. Cairn only calls its loader for a local folder (`AutoTokenizer.from(modelFolder:)`). Tests read fixture files with `Data(contentsOf:)` only.

## User-facing statement

In-app copy: `PrivacyView` / `PrivacyStatement` in the Cairn app (toolbar **Privacy** on the note list).