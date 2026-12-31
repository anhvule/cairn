# 0017: Natural Language stays the default embedder

**Date:** 2026-12-31 · **Status:** accepted, on Mac and simulator numbers; an iPhone run is still owed

## Context
[#17](https://github.com/anhvule/cairn/issues/17) asks for a second embedder, converted and compressed by hand and run through Core AI, and whether it beats `NLContextualEmbedding`. The first version of `CoreAIEmbedder` used Core ML and had never been run.

## Options
1. `NLContextualEmbedding`: in the OS, 512 numbers per vector.
2. all-MiniLM-L6-v2: converted with `coreai-torch`, compressed to 8 bits with `coreai-opt`, 22.8 MB, 384 numbers per vector. [python/README.md](../../python/README.md) has the commands.

## Decision
**Natural Language stays the default.** Core AI can be chosen in Advanced settings.

- At the 20 results Ask is given, both found every answer, so Ask would get the same notes.
- Core AI put the right note higher, but on too few questions to be sure of it.
- Core AI needs two files copied to the phone by hand, and without them search only matches words. A default can't depend on that.
- Its Swift code has not run on an iPhone yet.

### How well each finds the note
Vectors made on the Mac, ranked by Cairn's search in the iOS 27.3 simulator. [Every rank and time](../../benchmarks/embedder-17/mac-simulator-2026-12-31.txt); `python/compare_embedders.sh` makes the file.

| | Questions | Right note in the first 20 | in the first 3 | first | Mean reciprocal rank |
|---|---|---|---|---|---|
| Ask questions, Natural Language | 4 | 1.000 | 0.750 | 0.750 | 0.786 |
| Ask questions, Core AI | 4 | 1.000 | 1.000 | 0.750 | 0.875 |
| Extra questions, Natural Language | 20 | 1.000 | 0.650 | 0.500 | 0.638 |
| Extra questions, Core AI | 20 | 1.000 | 0.900 | 0.700 | 0.790 |

- **Ask questions**: the four Ask eval cases that have an answer. The fifth asks for something no note says.
- **Extra questions**: one per Enrichment sample note, worded unlike the note, written before either embedder was run on them. Two are in Vietnamese.
- All 29 notes from both evals were in one store. With each Ask case in its own store of one or two notes, as the Ask eval runs it, both score 1.000 on everything, which says nothing.
- On the extra questions Core AI ranked the note higher 8 times, Natural Language 4 times, and 8 were level. A split like that is common by chance.

### Speed
| Median, ms (two passes) | Natural Language | Core AI |
|---|---|---|
| Load, then embed one word | 133.03, 104.03 | 271.92, 282.85 |
| Embed a question | 28.40, 18.65 | 274.95, 299.92 |
| Embed 80 words, the longest passage | 40.36, 30.88 | 290.09, 415.25 |
| Search 1,000 notes, without embedding the question | 14.31 | 8.70 |

These are **Mac figures, not iPhone figures**, and rough ones: other work kept this 10-core Mac's load average above 300, so the times are too long and moved between passes. The embedding rows can't be used to compare the two on a phone: Core AI's Python runtime runs on the CPU only, while Natural Language used whatever macOS gives it. Core AI also pads every text to 256 tokens, so a short question costs as much as a long passage. The search row is Cairn's own loop over the vectors, which is shorter for Core AI because its vectors are.

### Is the conversion right
Against the original PyTorch model, on 15 sentences: lowest cosine similarity 0.99849, mean 0.99939. The Swift tokenizer gave the same ids as Hugging Face's for 8,850 lines of this repo's notes and Swift files (all but those naming BERT's special tokens, which it reads as plain text), and for 4,970 of 5,000 strings of random characters. The mismatches looked at came from characters such as U+061D, which newer Unicode versions classify differently.

## Where each part ran
| | iPhone | iOS 27.3 simulator | This Mac (MacBookPro18,1, M1 Pro, macOS 26.7.1) |
|---|---|---|---|
| Core AI from Swift | not run | no: `no such module 'CoreAI'` | no: `Library not loaded: CoreAI.framework`, which needs macOS 27 |
| Core AI from Python | – | – | yes |
| `NLContextualEmbedding` | not run | no: `E5 model compilation failed` | yes, with the app's `NLEmbedder` |
| Cairn's index and search | not run | yes, over the vectors made on the Mac | – |

So on a simulator, semantic search always falls back to matching words.

## How to run it on an iPhone
Not done: the work was limited to the simulator. Copy the model over first ([python/README.md](../../python/README.md), step 4), keep the phone unlocked, then from the repo root:

```sh
TEST_RUNNER_CAIRN_EVALS=1 xcodebuild test -project app/Cairn.xcodeproj -scheme CairnEvals \
  -destination 'platform=iOS,id=<phone id>' DEVELOPMENT_TEAM=<team id> -allowProvisioningUpdates \
  SWIFT_OPTIMIZATION_LEVEL=-O \
  -only-testing:CairnEvals/SentenceEmbedderTests -only-testing:CairnEvals/EmbedderComparisonTests
```

Read the `EVAL` lines. Keep the Debug configuration: only Debug builds keep a test run away from the real notes.

## Consequences
- **A phone run could change this.** It would show whether the Swift path works at all, the real speed of both, and the cost of the first load. If Core AI is as fast there and its ranking lead holds on more questions, the open point is delivering the model with the app.
- The ranking lead matters more if Ask is ever given fewer than 20 results.
- Changing the embedder throws away every vector and embeds all notes again. Vectors still being made by the old one are dropped.
- Memory, battery and heat were not measured.
