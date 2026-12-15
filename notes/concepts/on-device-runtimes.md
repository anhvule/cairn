# On-device runtimes Cairn did not build with

One-page orientation for week 7 ([#18](https://github.com/anhvule/cairn/issues/18)). Cairn ships with **Apple Intelligence** (`SystemLanguageModel`) and optional **MLX** (`MLXLanguageModel` + downloaded weights). Everything below is context for when those are not the right tool.

## llama.cpp (GGUF)

**What it is:** A portable C++ inference engine built around the GGUF weight format, widely used in the open-source LLM ecosystem.

**Strengths:** Huge model catalog, mature quantisation, runs on many platforms including older Apple hardware.

**When over MLX or Apple's model:** You need a specific GGUF checkpoint, want cross-platform parity, or you are experimenting outside Apple's Foundation Models stack. Trade-off: you own integration, memory tuning, and Swift bridging yourself—Cairn deliberately did not take this path ([0002](../decisions/0002-mlx-as-open-model-runtime.md)).

## ExecuTorch

**What it is:** PyTorch's on-device runtime for exporting trained models to efficient mobile binaries.

**Strengths:** Natural fit when training stays in PyTorch; good for smaller vision, ranking, or classification networks—not only chat LLMs.

**When over MLX:** The workload is a non-generative or fixed-graph model, or Android/iOS must share one export pipeline. Less aligned with swapping Apple's `LanguageModel` protocol for Ask and Enrichment.

## LiteRT (TensorFlow Lite)

**What it is:** Google's lightweight runtime for `.tflite` models (formerly TensorFlow Lite).

**Strengths:** Broad Android and embedded support; well understood for classic ML.

**When over MLX:** Team standard is TFLite exports and mobile parity matters more than Apple's generative APIs. Not aimed at large language models on iOS in the way MLX is.

## ONNX Runtime

**What it is:** Microsoft's runtime for ONNX graphs, with mobile builds.

**Strengths:** Framework-neutral interchange; strong when export graphs are stable and ops are supported on device.

**When over MLX:** Pipelines already live in ONNX, or you need vendor-neutral deployment. LLM support exists but is not as turnkey as MLX on Apple silicon for Cairn's `LanguageModel`-shaped features.

## Private Cloud Compute (PCC)

**What it is:** Apple's extension of Intelligence for requests that need more capacity than the on-device model, processed in Apple's privacy-preserving cloud ([0003](../decisions/0003-private-cloud-compute-not-built.md)).

**Strengths:** Much larger effective context (documented around **32K** for `PrivateCloudComputeLanguageModel` on iOS 27) and stronger reasoning than the on-device window, with an entitlement-gated integration—not a server you operate.

**When over MLX or the on-device model:** Only when the **user** explicitly opts into cloud help for a task Cairn cannot complete locally. Cairn's default stance is on-device: note text is not sent upstream for capture, search, or Ask by default.

### When Cairn would hand off to PCC (and when it would not)

Ask v1 measured practical limits on the **~4K-token** on-device window (`contextSize` 4096 on the iOS 27.2 simulator; see [0003](../decisions/0003-private-cloud-compute-not-built.md) update and [0012](../decisions/0012-ask-v1.md)):

- Retrieval packs passages first and reserves about **a quarter of the window for the answer**, so several large notes or many semantic hits produce **omitted passages** before inference.
- **Multi-turn** Ask drops oldest turns when the next request would not fit, and retries **once** after `contextSizeExceeded` on a trimmed conversation.

Cairn addresses those limits **on device** today: trim conversation history, trim packed context, omit overflow passages, and surface citations from what fit. **PCC is not wired in** ([0003](../decisions/0003-private-cloud-compute-not-built.md)); a future hand-off would be for an **explicit** user choice when they want a long thread or a very wide set of cited passages at once—not as a silent fallback that ships note content to the cloud. MLX remains the open-model path beside Apple's on-device model; PCC is the Apple-hosted path beyond that window, not a replacement for local retrieval.

## Summary

| Runtime | Best for | In Cairn |
|--------|-----------|----------|
| `SystemLanguageModel` | Default Intelligence (Ask, Enrichment) | Shipped |
| MLX | Open LLMs via `LanguageModel` | Optional ([#16](https://github.com/anhvule/cairn/issues/16)) |
| llama.cpp | GGUF ecosystem | Comparison only |
| ExecuTorch / LiteRT / ONNX | Exported classic / cross-platform ML | Comparison only |
| Private Cloud Compute | Larger Apple-hosted models with explicit consent | Researched, not built ([#3](https://github.com/anhvule/cairn/issues/3)) |