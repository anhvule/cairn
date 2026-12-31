# The MLX backend, checked without an iPhone (issue #16)

Qwen3 1.7B, 4-bit ([mlx-community/Qwen3-1.7B-4bit](https://huggingface.co/mlx-community/Qwen3-1.7B-4bit), revision `3b1b1768`), run on 2026-12-31 on a MacBookPro18,1 (Apple M1 Pro, 32 GB, macOS 26.7.1), Xcode 27.3 (27C47), Release builds. Simulator: iPhone 18 Pro, iOS 27.3 (24C64).

**No iPhone run has been made, so there is no Apple vs MLX comparison for a phone yet.** The commands for one are at the end.

MLX can't start on a stock simulator. The simulator results come from Cairn's own code on a patched copy of MLX, on the Mac's CPU: see [`playground/mlx-simulator-cpu`](../../playground/mlx-simulator-cpu/README.md). They show that the code works and how good the answers are. Their speed and memory mean nothing for a phone.

## Speed

### Mac GPU, spike 15's loop

[mac-gpu-raw-loop.csv](mac-gpu-raw-loop.csv), 15:24, 3 passes, load average 29–40. This is the benchmark's four prompts in a hand-written loop, **not Cairn's backend**, which needs macOS 27. Command: [`playground/mlx-mac-benchmark`](../../playground/mlx-mac-benchmark/README.md).

| Prompt | Time to first token (median, range) | Output tokens | Tokens/s (median, range) | App memory |
|---|---|---|---|---|
| short-summary | 111 ms (97–803) | 10 | not measured | 1,047–1,061 MB |
| medium-summary | 375 ms (369–422) | 18 | not measured | 1,060–1,085 MB |
| question | 113 ms (112–115) | 6 | not measured | 1,048–1,063 MB |
| long-answer | 77 ms (75–87) | 256 | 38.3 (36.8–47.0) | 1,084–1,113 MB |

### Simulator, Mac CPU, Cairn's benchmark

One pass each, through `BenchmarkRunner` and `MLXLanguageModel`. Every prompt finished with token counts, and none had reasoning tokens. The second run also had MLX's memory limit raised, and the Mac was less busy, so the difference is not only the weights.

| File | Weights | Load average | long-answer |
|---|---|---|---|
| [simulator-cpu-suite-original-weights.csv](simulator-cpu-suite-original-weights.csv), 14:22–15:14 | as downloaded | 404 at the start, 49 at the end | 0.16 tokens/s |
| [simulator-cpu-suite-float32.csv](simulator-cpu-suite-float32.csv), 16:58–17:07 | `float32` copy | 297 at the start, 118 at the end | 1.22 tokens/s |

### Next to Apple's model

The system model's simulator run of the same prompts is in [the folder above](../README.md). It can't be compared with these: there Apple's model ran outside the app on hardware Cairn doesn't choose, here MLX ran on the CPU, and the Mac's load differed. The MLX prompts also count fewer input tokens (30, 299, 51 and 29), because each model has its own tokenizer.

## Ask eval

[simulator-cpu-ask.txt](simulator-cpu-ask.txt), 5 questions, one run. The simulator has no sentence embeddings, so notes were found by keyword or, for a broad question with no match, by taking recent ones.

| CitedExpected | Answered | NoCitationWhenMissing |
|---|---|---|
| 0.600 | 1.000 | 0.800 |

- Three of five got full marks.
- **missing** (no note has the answer): the model said so in its own words. The eval accepts only the fixed sentence, so it counts as a miss.
- **budget-worry**: "Any budget worries?" shares no word with "We are overspending on cloud infra every month", so no note was found and Cairn gave its fixed reply without asking the model. That is the missing embeddings, not MLX.

## Enrichment eval

[simulator-cpu-enrichment.txt](simulator-cpu-enrichment.txt), all 20 notes, one run in four parts, 17:14–17:57.

| Score | Mean | Cases it applies to |
|---|---|---|
| Produced | 1.000 | 20 |
| TitleLength | 1.000 | 20 |
| TitleWords | 0.850 | 20 |
| TagRecall | 0.625 | 20 |
| TagPrecision | 0.492 | 20 |
| TagReuse | 1.000 | 9 |
| NoStrayTag | 0.176 | 17 |

- **Structured output worked on every note**, with no fallback. Two notes are in Vietnamese and got Vietnamese titles.
- **Titles are good. Tags are not:** in 14 of the 17 notes that came with existing tags, the model added one that doesn't belong, such as "infra" on a dentist appointment. Cairn's prompt was written for Apple's model and was not changed here.

An earlier run of all 20 in one go hit its 60-minute limit and was thrown away.

## The same evals on Apple's model: not measured

The simulator used here could not run it, so there are no scores to compare with. In the package tests its context size read 0. In the app the benchmark failed on its first prompt, before and after restarting the simulator:

```
ModelManagerServices.ModelManagerError Code=1026
com.apple.SensitiveContentAnalysisML error 15 … ModelManagerServices.ModelManagerError Code=1001
```

## Still to run on the iPhone 15 Pro Max

These have not been tried. Building needs the Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`).

```bash
# Install Cairn as in ../README.md, then copy the weights (python/out/qwen3-1.7b-4bit) into it.
xcrun devicectl device copy to --device <udid> --domain-type appDataContainer \
  --domain-identifier dev.anhvule.Cairn \
  --source python/out/qwen3-1.7b-4bit --destination Documents/models/qwen3-1.7b-4bit

# Benchmark, the same prompts on each model.
for backend in system mlx; do
  xcrun devicectl device process launch --console --terminate-existing --device <udid> \
    dev.anhvule.Cairn -cairn-benchmark suite -cairn.language-model-backend $backend > iphone-15-pro-max-$backend.csv
done

# Both evals on each model. Keep the Debug configuration: a test run then stays away from the real notes.
TEST_RUNNER_CAIRN_EVALS=1 TEST_RUNNER_CAIRN_MLX_MODEL=qwen3-1.7b-4bit \
xcodebuild test -project app/Cairn.xcodeproj -scheme CairnEvals \
  -destination 'platform=iOS,id=<udid>' DEVELOPMENT_TEAM=<team> -allowProvisioningUpdates
```

Then choose MLX in Advanced and use Ask and a new note, and check two things nothing here could: that the memory check leaves enough room, and what happens to a note being enriched when Cairn goes to the background.
