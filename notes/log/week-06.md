# Week 06: the raw MLX loop and quantization

**Dates:** 2026-12-10 → _ · **Hours:** _

> Draft written by the agent that built the spike (issue #15). Rewrite "Learned" in your own words (PLAN.md).

## Built
- A [spike app](../../playground/spike-15-mlx-loop/README.md) that runs Qwen3-1.7B on the 15 Pro Max with a hand-written token loop.
- [`python/quantize.sh`](../../python/quantize.sh): converts a Hugging Face model to 4-bit and 8-bit MLX weights.
- Done early, ahead of weeks 2–5. The MLX backend in the app (issue #16) is still to do.

## Learned (in my own words)
- Generation is a loop: text → chat template → token IDs → prefill → then one model pass per token. [`Loop.swift`](../../playground/spike-15-mlx-loop/Sources/MLXLoop/Loop.swift) is the whole thing.
- The model does not stop by itself. `TokenIterator` hands you end-of-reply tokens like any other, and your loop has to check for them.
- A token is not a word. "tokenizes on-device" became `" token"`, `"izes"`, `" on"`, `"-device"`, and each digit is its own token.
- A token is not always printable text either, so decoding is streamed through a detokenizer that holds back half-finished characters.
- Its `next()` returns `""`, not `nil`, when it has nothing new. A `while let` around it hung the app forever on the first generation.
- `mlx-swift-lm` 3.x ships no tokenizer and no downloader. You pass in your own, so a local folder and no network is easy.
- Weights load lazily. Without forcing them in, load time and memory look better than they are.
- 4-bit is about 1.7× faster than 8-bit and uses a bit over half the memory. See the [quantization note](../concepts/quantization.md).

## Numbers (measured on the 15 Pro Max)
| What | Value | How measured |
|---|---|---|
| Decode speed, 4-bit / 8-bit | 43 / 25 tok/s | median of 10 prompts, 2 passes |
| App memory after load, 4-bit / 8-bit | 1.06 / 1.92 GB | `phys_footprint` |
| Weights, 4-bit / 8-bit | 0.97 / 1.83 GB | file size |
| Load time, 4-bit / 8-bit | 0.6 / 1.1 s | load plus forced `eval`, files likely cached |
| Time to first token | 0.16–0.20 s | median, prompts of 19–48 tokens |

Full table and replies: [benchmarks/spike-15](../../benchmarks/spike-15/README.md).

## Confused me / open questions
- Both quantizations told me a token is an authentication token. Is that the prompt or the model size?
- How much memory may this app use before iOS kills it? The limit was not measured.
- Does speed hold over a long, hot run? That is the benchmark screen's job (issue #14).

## Cut or deferred
- Screen recording.
- Sustained run, battery.

## Demo
_Not recorded yet._
