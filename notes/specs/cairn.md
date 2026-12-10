# Spec: Cairn, a private on-device "second brain"

**Status:** ready-for-agent · **Written:** 2026-12-10 · **Source:** the grilling session and [PLAN.md](../../PLAN.md)

> Published as [anhvule/cairn#1](https://github.com/anhvule/cairn/issues/1). Discussion and status updates happen there; keep this copy in step with it when the spec changes.

## Problem Statement

My notes are scattered across forms: a quick typed thought, a voice memo on a walk, a photo of a whiteboard or a printed page. When I need one later, I can't find it unless I remember the exact words I used. Voice memos and photos can't be searched at all. I'd like an assistant that can answer "what did I decide about X?" from my own notes. But my notes are private, and I don't want them sent to a cloud AI service, or to depend on a connection or a subscription.

## Solution

Cairn is an iPhone app (iOS 27+) where I capture notes by text, voice or photo, and everything else happens **on the device**:

- **Capture:** voice is transcribed and photos are scanned for text, so every note becomes searchable text.
- **Enrichment:** each note automatically gets a title, tags and a short summary, which I can edit.
- **Search:** I search by meaning, not just exact words. "Budget worries" finds a note that says "we're overspending on infra".
- **Ask:** I ask questions in plain language. Cairn answers from my notes only and shows which notes the answer came from.

It keeps working when Apple Intelligence is off or unavailable. Capture and keyword search still work, and AI features explain what's missing and catch up when they can.

For advanced users, Cairn can swap Apple's built-in model for a downloadable open model, and it has a benchmark screen that measures how each model performs on this phone.

## User Stories

### Capture

1. As a note-taker, I want to type a quick text note, so that I can record a thought in seconds.
2. As a note-taker, I want to record a voice note, so that I can capture ideas when typing is inconvenient.
3. As a note-taker, I want to see my speech transcribed live while I record, so that I know it's being heard correctly.
4. As a note-taker, I want a voice note transcribed even when I'm offline, so that capture never depends on a connection.
5. As a note-taker, I want to import an existing audio file as a note, so that old voice memos become searchable.
6. As a note-taker, I want to scan a document or whiteboard with the camera, so that its text becomes part of my notes.
7. As a note-taker, I want to pick a photo from my library as a note, so that screenshots and photos of pages become searchable.
8. As a note-taker, I want the original audio or image kept with the extracted text, so that I can check the source when the transcription or OCR is wrong.
9. As a note-taker, I want to correct a transcript or OCR text by hand, so that search and answers use the right words.
10. As a note-taker, I want a note saved the moment I finish capturing it, even if the AI work isn't finished, so that I never lose a thought while waiting.

### Enrichment

11. As a note-taker, I want each note to get a short, descriptive title automatically, so that my list is scannable without my writing titles.
12. As a note-taker, I want a few relevant tags suggested for each note, so that related notes group together without manual filing.
13. As a note-taker, I want suggested tags to reuse my existing tags where they fit, so that I don't end up with near-duplicates like "budget" and "budgets".
14. As a note-taker, I want a one- or two-sentence summary of long notes, so that I can skim without opening them.
15. As a note-taker, I want to edit or remove any generated title, tag or summary, so that I stay in control of my notes.
16. As a note-taker, I want my edits never overwritten by later automatic enrichment, so that corrections stick.
17. As a note-taker, I want to see when a note is still being enriched, so that I understand why its title or tags are missing.
18. As a note-taker, I want notes captured while AI was unavailable to be enriched automatically once it becomes available, so that nothing stays half-processed.
19. As a note-taker, I want very long notes handled gracefully, with no failure and no silently truncated summary, so that long transcripts still get useful titles and tags.
20. As a note-taker, I want to filter my notes by tag, so that I can review everything on a topic.

### Search

21. As a note-taker, I want to search by meaning, so that I find notes even when I don't remember the exact wording.
22. As a note-taker, I want results ranked by relevance, with the matching passage shown, so that I can see why each note matched.
23. As a note-taker, I want search to cover transcripts and OCR text as well as typed notes, so that voice and photo notes are first-class.
24. As a note-taker, I want search to work instantly and offline, so that it feels like part of the phone, not a service.
25. As a note-taker, I want a newly captured note to be searchable within seconds, so that I can trust search to be complete.
26. As a note-taker, I want keyword search still to work when meaning-based search is unavailable, so that I can always find something.

### Ask (chat with my notes)

27. As a note-taker, I want to ask a question in plain language, so that I get an answer instead of a list of notes to read.
28. As a note-taker, I want the answer to stream in as it's generated, so that I'm not staring at a spinner.
29. As a note-taker, I want every answer to cite the notes it used, and to open them with a tap, so that I can verify it.
30. As a note-taker, I want Cairn to say when my notes don't contain the answer, instead of making one up, so that I can trust it.
31. As a note-taker, I want to ask follow-up questions in the same conversation, so that I can dig deeper naturally.
32. As a note-taker, I want long conversations to keep working by dropping or condensing older turns, not by failing, so that the small on-device context window doesn't break the experience.
33. As a note-taker, I want to ask about notes from a time period ("what did I note last week about hiring?"), so that I can review recent thinking.
34. As a note-taker, I want to start a fresh conversation at any time, so that old context doesn't confuse new questions.
35. As a note-taker, I want a clear, friendly message when a question is refused by Apple's safety guardrails, so that I'm not confused by a silent failure.

### Availability and fallback

36. As a note-taker on a device that doesn't support Apple Intelligence, I want Cairn still to work for capture and search, with AI features clearly marked as unavailable, so that the app is still useful.
37. As a note-taker who has turned Apple Intelligence off, I want Cairn to tell me how to turn it on, so that I can choose to unlock the AI features.
38. As a note-taker whose model is still downloading, I want to see that it's on the way, and have features turn on by themselves when it's ready, so that I don't think the app is broken.
39. As a note-taker, I want the app never to crash or hang because the model is unavailable, busy or errored, so that it feels dependable.

### Privacy

40. As a privacy-conscious note-taker, I want my note content never sent over the network, so that my notes stay mine.
41. As a privacy-conscious note-taker, I want a plain statement in the app of what runs on the device, so that I can trust the claim.
42. As a note-taker, I want to delete a note and have it gone from search and from future answers, so that deletion actually means deletion.

### Model backends (advanced)

43. As an advanced user, I want to choose between Apple's built-in model and a downloadable open model for Ask, so that I can compare quality and speed.
44. As an advanced user, I want to see an open model's download size and memory needs before downloading it, so that I don't fill my phone or crash the app.
45. As an advanced user, I want to delete downloaded model weights, so that I can reclaim storage.
46. As an advanced user, I want Cairn to stop me loading a model too large for my phone's memory, so that the app isn't killed mid-answer.

### Benchmarks (advanced)

47. As an advanced user, I want to run a fixed benchmark on each available model, so that I can compare them fairly on this phone.
48. As an advanced user, I want to see time to first token, tokens per second, peak memory, thermal state and battery cost for each run, so that I understand the real costs.
49. As an advanced user, I want benchmark runs to continue for a sustained period, so that I can see slowdowns from heat (thermal throttling), not just the first burst.
50. As an advanced user, I want to export benchmark results as CSV, so that I can chart them and publish them.

### Accessibility and polish

51. As a VoiceOver user, I want every capture, search and Ask control labelled, and streamed answers announced sensibly, so that I can use Cairn fully.
52. As a note-taker who uses large text, I want all screens to support Dynamic Type, so that I can read my notes comfortably.

### Developer (the learner building Cairn)

53. As the developer, I want all of Cairn's behaviour reachable through one core API, so that I can test it without the UI or a real model.
54. As the developer, I want to swap the language model through Apple's `LanguageModel` protocol, so that tests use a scripted fake and the app can move between Apple's model and MLX without rewrites.
55. As the developer, I want to swap the embedding model through a single small protocol, so that I can compare Natural Language embeddings with a converted Core AI model in week 7.
56. As the developer, I want quality evaluations for enrichment and Ask that I can re-run on every backend, so that I can tell when a prompt or model change made things worse.
57. As the developer, I want performance signposts around every model call, so that Instruments shows time to first token and generation time per feature.
58. As the developer, I want the search index rebuilt automatically when the embedding model changes, so that stored vectors never mix models.
59. As a portfolio reviewer, I want the README to show a demo and real benchmark numbers from a 15 Pro Max, so that I can judge the work quickly.

## Implementation Decisions

### Modules

- **CairnCore (the core package):** all of Cairn's behaviour lives here behind one public API. The SwiftUI app is a thin layer over it. The API has five operations:
  - **Capture:** text, audio (file or live), image (camera scan or photo). Returns the saved note immediately and schedules enrichment and indexing.
  - **Enrich:** title, tags and summary for a note. Runs in the background, and can be re-run on request.
  - **Search:** a query in, ranked results out (note, matching passage, score). Uses meaning-based search when the embedder is available, keyword otherwise.
  - **Ask:** a question plus conversation in, a streamed answer out, with the cited note IDs and a reason when no answer is possible.
  - **Availability:** current AI capability as observable state.
- **Note store:** SwiftData persistence for notes, their original audio and image files, chunks and vectors. Hidden behind the core API.
- **Capture pipeline:**
  - SpeechAnalyzer / SpeechTranscriber for audio, both live and from files.
  - VisionKit document scanning and Vision text recognition for images.
  - Produces a note's text plus a link to the original media.
- **Enrichment:** the Foundation Models framework with structured output. A `@Generable` type holds the title, a capped list of tags and a summary. The prompt includes the user's existing tags so they get reused. User-edited fields are flagged and never overwritten.
- **Index:**
  - Chunking splits notes by paragraph, with a token cap and a small overlap.
  - An embedding is stored per chunk, along with the embedder's ID and version.
  - Search is brute-force cosine similarity in memory. That's enough for thousands of notes, so there's no vector database. Changing this needs a decision record.
  - Core Spotlight with `SpotlightSearchTool` is a *(stretch)* comparison, not the default.
- **Ask:**
  - Retrieval runs before the model call. The top-ranked chunks are packed into the prompt up to a token budget computed from the model's `contextSize` and `tokenCount(for:)`, leaving room for the answer.
  - Instructions require answering only from the provided notes, citing note IDs, and saying so when the notes don't contain the answer.
  - Multi-turn conversations drop older turns when the next request wouldn't fit the budget. Context-overflow errors are handled with one retry on a trimmed conversation, never shown raw.
- **Tools:**
  - A custom tool for looking up notes by tag or date range (week 2) lets questions like "last week" work.
  - Vision's `OCRTool` is given to the model (week 3).
- **Model backends:**
  - The language model is injected as Apple's `LanguageModel` protocol (iOS 27).
  - The default is the system model (AFM 3 Core on the 15 Pro Max).
  - The open-model backend is `MLXLanguageModel` from `mlx-swift-lm` (week 6). Before that, the raw MLX generation loop is explored in the playground.
  - Switching backends with `DynamicProfile` is *(stretch)*.
  - Cairn defines no backend protocol of its own.
- **Embedder (new protocol, the only Cairn-defined seam besides the core API):** reports its ID, version and vector dimension, and turns a batch of texts into vectors.
  - Default: `NLContextualEmbedding`.
  - Week 7 alternative: a small embedding model converted with `coreai-torch`, compressed with `coreai-opt`, and run through Core AI.
  - Changing the active embedder triggers a re-index.
- **Availability:**
  - Maps the system model's availability (available, device not eligible, Apple Intelligence off, model not ready) to UI states with clear explanations.
  - Capture and keyword search never depend on it.
  - Notes waiting for enrichment are queued and processed when the model becomes available.
- **Open-model weights:**
  - Downloaded on demand with Background Assets, never bundled.
  - Download size and estimated memory are shown first.
  - Models whose estimated memory exceeds a safe share of the device's RAM are blocked.
  - Weights can be deleted.
- **Benchmarks:**
  - A fixed prompt suite run per backend, including a sustained run to expose heat-related slowdowns.
  - Records time to first token, tokens/s, peak memory, thermal-state changes and battery change.
  - Exports CSV to the repo's `benchmarks/` folder by hand.
  - `os_signpost` intervals around every model call make them visible in the Foundation Models and Core AI instruments.

### Platform and constraints

- **Minimum iOS 27** (decision record 0001). The app installs on any iOS 27 iPhone; AI features need Apple Intelligence support. The primary test device is the iPhone 15 Pro Max (8 GB RAM, AFM 3 Core).
- **No network access** for note content. No analytics. Private Cloud Compute is not used (decision record 0003).
- **Design for a ~4K context window.** Read `contextSize` at runtime rather than hard-coding it. (The 15 Pro Max on iOS 27.3 reports 8192; the iOS 27.2 simulator reports 4096.)
- MLX Swift is the only open-model runtime (decision record 0002).

## Testing Decisions

- **What makes a good test:**
  - It goes through CairnCore's public API and checks observable outcomes: a captured note exists with the right text; search ranks the relevant note first; an answer cites the notes it used; a "no answer" reason appears when the notes don't cover the question; enrichment never overwrites user edits; an unavailable model leaves capture and search working.
  - Tests never assert on the exact wording of a prompt, on internal call order, or on SwiftUI view structure.
- **Fake language model:**
  - A scripted fake that conforms to Apple's `LanguageModel` protocol and is injected through the core API.
  - It can return structured enrichment output, streamed text, a context-overflow error and a guardrail refusal.
  - **Checked:** a fake can conform. The protocol has no availability, context size or token count, so those are injected beside the model ([decision 0004](../decisions/0004-testing-the-language-model.md)).
- **Fake embedder:** deterministic, for example hashed bag-of-words vectors, so ranking tests are meaningful and repeatable.
- **Device-only capture tests:** speech and OCR are not faked. Recorded audio clips and document images run through the real frameworks on the 15 Pro Max. Assertions check that key phrases appear rather than an exact transcript.
- **Modules tested:** CairnCore via its API, covering capture, enrichment, index and search, Ask with context budgeting, and availability handling.
  - Only a launch smoke test at the UI level.
- **Quality evaluations (separate from tests):** the Evaluations framework runs on the real model.
  - A 20-case tagging and title set (week 2).
  - A retrieval and Ask set with expected cited notes (week 4).
  - Re-run per backend (week 6) and after prompt changes (week 8).
- **Benchmarks are not tests.** They're recorded runs whose results go in `benchmarks/` and the README.
- **Prior art:** none yet; the repo has no code. Use Swift Testing for new tests.

## Out of Scope

- Training or fine-tuning models, and Foundation Models adapters (deprecated in OS 27).
- Building on Private Cloud Compute or any cloud model (researched only).
- iOS 26 support, and Android or other cross-platform targets.
- Building with llama.cpp, ExecuTorch, LiteRT or ONNX Runtime (week 7 one-page comparison only).
- iCloud sync, multiple devices, sharing or collaboration.
- iPad- or Mac-specific UI (iPhone first).
- Speaker diarization (telling speakers apart) in voice notes.
- Image understanding through prompt attachments as a committed feature. It's a stretch check in week 3, because AFM 3 Core may not support it.
- Image generation.
- App Store release (optional, not committed).

## Further Notes

- **This is a learning project first.** Each capability maps to a week in [PLAN.md](../../PLAN.md):
  - capture of text plus availability: week 1
  - enrichment and tools: week 2
  - voice and photo capture: week 3
  - search and Ask: week 4
  - benchmarks: week 5
  - MLX backend: week 6
  - Core AI embedder: week 7
  - polish, evals and weights download: week 8
- **Glossary.**
  - *Note:* one captured item and its text.
  - *Capture:* creating a note from text, audio or image.
  - *Enrichment:* the generated title, tags and summary.
  - *Chunk:* a piece of a note's text that gets embedded.
  - *Embedder:* turns text into vectors.
  - *Index:* chunks plus vectors, used by search.
  - *Ask:* answering a question from notes, with citations.
  - *Backend:* the language model behind Ask and Enrichment.
  - *Benchmark run:* one measured run of the fixed prompt suite on one backend.
- **Facts still to check on the device:** see "Facts to check yourself" in PLAN.md. They cover the context window size, image attachment support on AFM 3 Core, and the memory use of each candidate MLX model.
- **Related decision records:**
  - [0001 iOS 27 minimum](../decisions/0001-ios-27-minimum.md)
  - [0002 MLX as the open-model runtime](../decisions/0002-mlx-as-open-model-runtime.md)
  - [0003 Private Cloud Compute not built](../decisions/0003-private-cloud-compute-not-built.md)
