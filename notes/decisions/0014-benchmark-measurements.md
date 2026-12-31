# 0014: What the benchmark measures, and how

**Date:** 2026-12-31 · **Status:** accepted

## Context
The first benchmark screen ([#14](https://github.com/anhvule/cairn/issues/14)) counted words in every streamed snapshot, read memory twice, and repeated the prompts a fixed number of times. The stream is cumulative, so its tokens per second were far too high.

## Decision
- **Tokens** are `snapshot.usage.output.totalTokenCount`, the framework's own count (iOS 27). Nothing is estimated from the text. It includes tokens the model spent thinking, which are not in the reply; `reasoning_tokens` says how many. A model that reports no input or no output tokens is an error, not a zero.
- **Time to first text**, not first token. On the simulator the system model delivers about ten tokens at a time. The export says how many tokens the first text held (`first_text_tokens`).
- **Tokens per second** is the tokens after the first text over the time they took. A reply with fewer than 50 such tokens has no speed: it lands in one or two bursts, and the first Release run gave 308,190 tokens/s for a 17-token reply. In the suite only `long-answer` is long enough.
- **Memory** is the highest `phys_footprint` of Cairn, sampled every 20 ms while the prompt runs. This is what iOS limits. The system model runs in another process, so its memory is not included. An in-process model such as MLX is.
- **Heat and battery** are read before and after each prompt. The simulator has neither, so the fields are empty there. `battery_state` says whether the phone was charging; a battery change on a cable means nothing.
- **Sustained run:** the suite repeats for 5 minutes. No prompt starts after that, so a run ends one prompt later. The screen charts speed over time and compares each prompt's median in the first and last minute.
- **Replies** use greedy sampling and stop near 256 tokens, so runs are comparable. Each prompt gets a new session.
- **The backend is a parameter:** `BenchmarkRunner(backend:model:availability:)` takes any `LanguageModel`. The screen checks the availability of the backend it measures.
- **Failures are errors.** An unavailable model says why. Samples measured before a failure stay on screen. From the command line they are printed too, then the prompt and the underlying error go to stderr and the app exits non-zero.
- **Signposts** (`dev.cairn`, category `LanguageModel`) wrap each language model call: `SummaryStream`, `Enrichment`, `EnrichmentPart`, `Ask`, `AskSpotlight`, `Benchmark`. They are at the session call, so they cover every backend.

`-cairn-benchmark suite` or `-cairn-benchmark sustained` starts a run at launch, prints the CSV and quits. It uses an in-memory store and never opens the person's notes.

## Consequences
- Changing a prompt makes new results incomparable with saved ones.
- Four prompts are a speed test, not a quality test.
- `OSLogStore` does not return signposts, so no unit test checks them. `log stream --signpost` does; see [benchmarks](../../benchmarks/README.md).
- No iPhone run has been made. How many tokens arrive at a time on the phone, and so whether 50 is the right minimum, is still to check there.
