# 0016: The MLX backend is `MLXLanguageModel` from mlx-swift-lm

**Date:** 2026-12-31 · **Status:** accepted

## Context
Advanced settings offer **Apple Intelligence** or **MLX** for Ask and Enrichment ([#16](https://github.com/anhvule/cairn/issues/16)). The first version had a function named `MLXLanguageModel(directory:)` that always returned nil, so choosing MLX could never work, and its evals ran on a scripted model.

`MLXLanguageModel` is not in Apple's SDK. It is a type in the `MLXFoundationModels` product of [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) and conforms to Apple's `LanguageModel`.

## Decision
- **Use that type as it is.** No Cairn backend protocol and no conformance of our own. `MLXModel.make(directory:)` builds it from a folder of weights.
- **Exact versions:** mlx-swift-lm 3.33.0, mlx-swift 0.33.1, swift-transformers 1.4.0 (for the tokenizer, which mlx-swift-lm doesn't include). `Package.resolved` is committed.
- **Model:** Qwen3 1.7B, 4-bit, the one measured in [spike 15](../../benchmarks/spike-15/README.md).
- **Structured output works without a fallback.** The adapter turns `NoteEnrichment`'s schema into a grammar and only lets the model pick tokens that fit it. Results: [benchmarks/mlx-16](../../benchmarks/mlx-16/README.md).
- **Thinking is off.** Cairn doesn't declare the reasoning capability, and the adapter then tells Qwen3 not to think.
- **Context budget:** 4,096 tokens, counted with the model's own tokenizer. The model can read 40,960, but each token held costs about 112 KB (calculated), so Cairn uses a tenth of that. It is half of what the system model reports on the 15 Pro Max (8,192), so long notes are split sooner and Ask reads fewer notes at once.
- **Weights** are a folder in `Documents/models` with `config.json`, the tokenizer files and `.safetensors`. The chosen folder is used, or else the first complete one. [0019](0019-model-weights-download.md) is about downloading them.
- **Switching takes effect at once.** Pending notes go to the new model. Leaving MLX frees its memory, and a request made after that waits until it has been freed: freeing also cancels a load in progress, so a quick switch back could otherwise lose the new one. That wait is a small wrapper around the type (`DelayedLanguageModel`).
- **Memory is also freed** on a memory warning, and when weights are deleted. An answer in progress finishes first. One that was still waiting for the model to load fails with "The model is busy. Try again in a moment."
- **Weights that arrive while Cairn runs** are picked up within two seconds, or by the next question.
- **Memory:** before loading, the size of the weights plus 650 MB must fit in what iOS says the app may still use (`os_proc_available_memory`). The 650 MB is about 470 MB for a full context (calculated) plus the 146 MB spike 15 measured beside the weights.
- **A model that can't run is an availability state,** like Apple's: needs a real iPhone, no weights, not enough memory, couldn't be loaded. Each has its own message. After a failed load Cairn doesn't try again until Advanced is opened.

## Where it runs
| | Stock MLX | Used for |
|---|---|---|
| iPhone | expected to work: spike 15 ran the same model and MLX version there. **This code has not been run on one** | the app |
| Simulator | no. It ends the process, on the CPU too | Cairn never starts MLX there and says why |
| Simulator, patched MLX, CPU only | yes | checking this code: [`playground/mlx-simulator-cpu`](../../playground/mlx-simulator-cpu/README.md) |
| This Mac (macOS 26.7.1) | the model yes, `LanguageModelSession` no: it needs macOS 27 | speed on a real GPU: [`playground/mlx-mac-benchmark`](../../playground/mlx-mac-benchmark/README.md) |

The exact errors are in the first README.

## Consequences
- **Building Cairn now needs Xcode's Metal Toolchain:** `xcodebuild -downloadComponent MetalToolchain`, once per Xcode version. Without it every build of the app fails, for the simulator too.
- **An answer in Ask appears all at once on MLX.** Ask offers the model a photo-reading tool, and with tools the adapter sends the text only when it is complete.
- **The adapter doesn't limit the reply to the context budget.** It stops a reply at 4,096 tokens.
- iOS stops GPU work from an app in the background. What happens to an enrichment then has not been tested.
- **Tags need work before MLX is a good choice for Enrichment.** In the eval it put an unrelated existing tag on most notes. The prompt was written for Apple's model. That is one run on a Mac's CPU with a `float32` copy of the weights, with nothing from Apple's model to compare it to; a phone run of both could change this.
- `DynamicProfile` (stretch) was not tried.
