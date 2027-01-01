# Week 06: the raw MLX loop and quantization

**Dates:** 2026-12-10 → _ · **Hours:** _

> Draft written by the agent that built the spike (issue #15). Rewrite "Learned" in your own words (PLAN.md).

## Built
- A [spike app](../../playground/spike-15-mlx-loop/README.md) that runs Qwen3-1.7B on the 15 Pro Max with a hand-written token loop.
- [`python/quantize.sh`](../../python/quantize.sh): converts a Hugging Face model to 4-bit and 8-bit MLX weights.
- Done early, ahead of weeks 2–5.
- The [MLX backend in the app](../decisions/0016-mlx-backend.md) (issue #16, 2026-12-31): Ask, Enrichment and the benchmark can run on Qwen3-1.7B through Apple's `LanguageModel`. Checked on a Mac, not yet on the phone.

## Learned (in my own words)
- Generation is a loop: text → chat template → token IDs → prefill → then one model pass per token. [`Loop.swift`](../../playground/spike-15-mlx-loop/Sources/MLXLoop/Loop.swift) is the whole thing.
- The model does not stop by itself. `TokenIterator` hands you end-of-reply tokens like any other, and your loop has to check for them.
- A token is not a word. "tokenizes on-device" became `" token"`, `"izes"`, `" on"`, `"-device"`, and each digit is its own token.
- A token is not always printable text either, so decoding is streamed through a detokenizer that holds back half-finished characters.
- Its `next()` returns `""`, not `nil`, when it has nothing new. A `while let` around it hung the app forever on the first generation.
- `mlx-swift-lm` 3.x ships no tokenizer and no downloader. You pass in your own, so a local folder and no network is easy.
- Weights load lazily. Without forcing them in, load time and memory look better than they are.
- `MLXLanguageModel` comes from `mlx-swift-lm`, not from Apple. It plugs into `LanguageModelSession`, so Ask and Enrichment needed no code of their own for it.
- Structured output on an open model is a grammar: at each step the model may only pick tokens that keep the JSON valid.
- MLX doesn't just run badly on the simulator, it ends the app. The app has to ask "can this run here?" before touching it.
- On a CPU, MLX has no fast path for `bfloat16`. Storing the same numbers as `float32` made the checks much faster.
- 4-bit is about 1.7× faster than 8-bit and uses a bit over half the memory. See the [quantization note](../concepts/quantization.md).

## Numbers (measured on the 15 Pro Max)
| What | Value | How measured |
|---|---|---|
| Decode speed, 4-bit / 8-bit | 43 / 25 tok/s | median of 10 prompts, 2 passes |
| App memory after load, 4-bit / 8-bit | 1.06 / 1.92 GB | `phys_footprint` |
| Weights, 4-bit / 8-bit | 0.97 / 1.83 GB | file size |
| Load time, 4-bit / 8-bit | 0.6 / 1.1 s | load plus forced `eval`, files likely cached |
| Time to first token | 0.15–0.20 s | median, prompts of 19–48 tokens |

Full table and replies: [benchmarks/spike-15](../../benchmarks/spike-15/README.md).

The MLX backend's numbers come from a Mac and are in [benchmarks/mlx-16](../../benchmarks/mlx-16/README.md). Apple vs MLX on the phone is not measured yet.

## Confused me / open questions
- Both quantizations told me a token is an authentication token. Is that the prompt or the model size?
- How much memory may this app use before iOS kills it? The limit was not measured.
- What happens to a note being enriched by MLX when the app goes to the background? iOS stops GPU work there.
- Does speed hold over a long, hot run? That is the benchmark screen's job (issue #14).

## Cut or deferred
- Screen recording.
- Sustained run, battery.

## Demo
_Not recorded yet._
