# On-device AI for iOS — 8-week plan

Agreed 2026-12-10. Learning project for an iOS engineer with no prior ML background.

## Goal

Become an **iOS engineer who can own on-device AI features**: build them well, and explain the trade-offs (speed, memory, heat, privacy, battery) in interviews and design reviews.

The evidence is one public app, **Cairn** (working name), plus two blog posts and a set of notes written in your own words.

Out of scope: becoming a mobile ML engineer, training models, and PyTorch.

## Constraints

| | |
|---|---|
| Time | 4–6 h/week for 8 weeks |
| Test device | iPhone 15 Pro Max (A17 Pro, 8 GB RAM). Runs **AFM 3 Core** (3B), not Core Advanced |
| Dev machine | M1 Pro Mac, 32 GB, Xcode 27.2 |
| Minimum OS | **iOS 27**, with a fallback when Apple Intelligence is off, unsupported or still downloading |
| Python | Minimal: one `uv` environment in `python/` for `mlx-lm`, `coreai-torch` and `coreai-opt` |

## The app: Cairn, a private "second brain"

Capture notes by text, voice or photo. Cairn transcribes, reads text in photos (OCR), tags and summarizes them, searches by meaning, and answers questions about your notes. All of it runs on the device.

## Rules

- **Done each week:**
  1. The feature is merged and runs on the 15 Pro Max.
  2. A short screen recording.
  3. A `notes/log/week-NN.md` entry: what you learned, the numbers you measured, what confused you.
  4. A decision record in `notes/decisions/` for every real choice.
- **If a week runs over,** cut its *(stretch)* items first, then other scope within that week. Never push the next week back.
- **Experiments** go in `playground/`. Only finished features go in `app/`.
- **Theory is introduced the week a feature needs it.** Write each concept in your own words in `notes/concepts/`.

## Weekly plan

| Wk | Build | Theory | Watch |
|---|---|---|---|
| 1 | App skeleton (SwiftUI + SwiftData). Foundation Models: availability and fallback UI, streaming summary, read `contextSize`, `tokenCount(for:)` and `usage` | What a model is, inference, tokens | WWDC25 286, WWDC26 241 |
| 2 | Auto title and tags with `@Generable`, instructions, handling the context limit, first custom `Tool`. A 20-case tagging eval with the **Evaluations** framework | Sampling (temperature, top-p), context window | WWDC25 301, WWDC26 298 |
| 3 | Voice notes with `SpeechAnalyzer` / `SpeechTranscriber`. VisionKit document scanning and Vision OCR. Give the model `OCRTool`. *(stretch)* check whether image `Attachment` works on AFM 3 Core | CPU vs GPU vs Neural Engine | WWDC25 277, WWDC26 237 |
| 4 | Your own search first: `NLContextualEmbedding`, chunking, cosine similarity. Then "chat with my notes" within the ~4K context. *(stretch)* compare with Core Spotlight and `SpotlightSearchTool`. **Blog post #1** | Embeddings, similarity, chunking, retrieval | WWDC26 246 |
| 5 | Benchmark screen: time to first token, tokens/s, peak memory, thermal state, battery. Foundation Models instrument and `os_signpost` | Memory bandwidth, KV cache | WWDC26 243 |
| 6 | MLX, step 1 in `playground/`: the raw `MLXLLM` loop from `mlx-swift-lm` (load, tokenize, generate). Step 2 in the app: `MLXLanguageModel` through Apple's `LanguageModel` protocol, benchmarked against AFM 3 Core. Quantize one model at 4-bit and 8-bit with `mlx-lm` and compare. *(stretch)* switch backends with `DynamicProfile` | Quantization | WWDC26 242, 339 |
| 7 | Core AI: convert a small embedding model with `coreai-torch`, compress it with `coreai-opt`, compare with `NLContextualEmbedding` on search quality and speed. Write the one-page runtime comparison (llama.cpp, ExecuTorch, LiteRT, ONNX Runtime, Private Cloud Compute) | Model conversion, compression (quantization, palettization, pruning) | WWDC26 324, 325, 326 |
| 8 | Polish: fallbacks, downloading model weights (Background Assets), privacy review, run the evals again, README, demo video, **blog post #2** (Apple's model vs MLX on a 15 Pro Max), interview notes | — | — |

Week 6 is the heaviest. Cut its stretch items first.

## Theory to cover ("just enough")

What a model is (weights, inference vs training), tokens, embeddings and similarity, transformers at an intuition level, the context window and KV cache, sampling, quantization, why memory bandwidth limits generation speed, and CPU vs GPU vs Neural Engine.

Skipped: the maths of training (backpropagation) and training models.

General sources: 3Blue1Brown's *Neural networks* and *Transformers* videos, and Karpathy's *Intro to Large Language Models*.

## Facts to check yourself (from research on 2026-12-10)

- **Context window on the 15 Pro Max:** probably 4K tokens (an Apple engineer on the forums); the WWDC26 sample printed 8192, likely on a Core Advanced device. Read `SystemLanguageModel.default.contextSize` at runtime in week 1.
  - **Measured on the 15 Pro Max (iOS 27.3, 2026-12-10): `contextSize` = 8192**, not the 4K expected above.
  - `tokenCount(for:)` on the phone: 17 for a 67-character sentence, 161 for 679 characters (that sentence ten times), 69 for a two-field `@Generable` schema. [Probe](playground/spike-3-language-model/README.md).
  - The iOS 27.2 simulator reported 4096, so don't take limits from the simulator.
- **Image `Attachment` on AFM 3 Core:** may need Core Advanced. Test in week 3.
  - **Not checked on the 15 Pro Max yet (2026-12-15).** Ask uses Vision's text from `OCRTool` on the image file instead of prompt attachments.
- **Foundation Models adapters:** deprecated. The toolkit doesn't work with OS 27. Out of scope.
- **Core ML:** now for non-neural models only. Neural models use **Core AI**.
- **MLX Swift LLM packages:** moved to [`ml-explore/mlx-swift-lm`](https://github.com/ml-explore/mlx-swift-lm) (3.33.0 at time of writing). Its `MLXFoundationModels` module needs the iOS 27 SDK.
- **Models to try on 8 GB, at 4-bit:**
  - In the `mlx-swift-lm` registry: Gemma 3 1B (QAT), Qwen3 1.7B / 4B, Llama 3.2 1B / 3B, Gemma 4 E2B / E4B.
  - Phi-4-mini is named by blogs but is not in that list. Measure memory yourself before trusting any model.
  - **Measured on the 15 Pro Max (2026-12-10): Qwen3-1.7B** uses 1.06 GB at 4-bit (43 tok/s) and 1.92 GB at 8-bit (25 tok/s). [Results](benchmarks/spike-15/README.md).

## Sources

**WWDC26**
- [241 What's new in the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2026/241)
- [242 Build agentic app experiences with the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2026/242)
- [243 Debug and profile agentic app experiences with Instruments](https://developer.apple.com/videos/play/wwdc2026/243)
- [298 Meet the Evaluations framework](https://developer.apple.com/videos/play/wwdc2026/298)
- [237 What's new in image understanding](https://developer.apple.com/videos/play/wwdc2026/237)
- [246 LLM search using Core Spotlight](https://developer.apple.com/videos/play/wwdc2026/246)
- [324 Meet Core AI](https://developer.apple.com/videos/play/wwdc2026/324)
- [325 Dive into Core AI model authoring and optimization](https://developer.apple.com/videos/play/wwdc2026/325)
- [326 Integrate on-device AI models into your app using Core AI](https://developer.apple.com/videos/play/wwdc2026/326)
- [339 Bring an LLM provider to the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2026/339)
- [WWDC26 machine learning guide](https://developer.apple.com/wwdc26/guides/machine-learning/)

**WWDC25 (still the baseline)**
- [286 Meet the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2025/286)
- [301 Deep dive into the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2025/301)
- [360 Discover machine learning & AI frameworks on Apple platforms](https://developer.apple.com/videos/play/wwdc2025/360)
- [277 SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277)

**Docs and code**
- [Foundation Models updates](https://developer.apple.com/documentation/updates/foundationmodels)
- [Core AI docs](https://developer.apple.com/documentation/coreai)
- [coreai-optimization](https://apple.github.io/coreai-optimization)
- [apple/coreai-models](https://github.com/apple/coreai-models)
- [apple/foundation-models-utilities](https://github.com/apple/foundation-models-utilities)
- [Apple Foundation Models, 3rd generation (ML research blog)](https://machinelearning.apple.com/research/introducing-third-generation-of-apple-foundation-models)
- [ml-explore/mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm)
- [ml-explore/mlx-swift-examples](https://github.com/ml-explore/mlx-swift-examples)
