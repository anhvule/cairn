# 0013: Ask keeps Cairn's own index, not Core Spotlight

**Date:** 2026-12-31 · **Status:** accepted, on simulator numbers; an iPhone run is still owed

## Context
[#13](https://github.com/anhvule/cairn/issues/13) asks whether Ask should find notes with Cairn's own index or with Apple's: Core Spotlight, searched by the model through `SpotlightSearchTool`. The first version of this record compared them without measuring anything.

## Options
1. **Cairn's index**: Cairn searches before the model runs and packs the best passages into the prompt.
2. **Core Spotlight**: the model is given `SpotlightSearchTool`, writes a search, and reads what comes back.

## Decision
**Cairn's index stays the default.** Spotlight can be chosen in Advanced settings.

- In the simulator Cairn found the right note for every question. Spotlight's best was 10 of 24.
- That is not a fair test of Spotlight's search by meaning, which can't run there. It is enough to not switch, and not enough to say Spotlight is worse on an iPhone.
- Two points don't depend on the numbers. With Spotlight, finding anything depends on the search the model writes. And its citations are whole notes, where Cairn cites the passage.

### How well each finds the note
The same 29 notes and 24 questions as [decision 0017](0017-core-ai-embedder.md), asked through `CairnEngine.ask`. **iOS 27.3 simulator**, on a MacBookPro18,1 (M1 Pro, macOS 26.7.1). [Every rank and time](../../benchmarks/spotlight-13/simulator-2026-12-31.txt); `python/compare_spotlight.sh` makes the file.

| | Ask questions (4): found | Mean reciprocal rank | Extra questions (20): found | Mean reciprocal rank | Notes returned, mean over the extra questions |
|---|---|---|---|---|---|
| Cairn, Natural Language vectors | 4 | 0.786 | 20 | 0.638 | 20.0 |
| Cairn, matching words | 1 | 0.250 | 17 | 0.447 | 13.3 |
| Spotlight, any of the words | 2 | 0.375 | 8 | 0.375 | 0.6 |
| Spotlight, by meaning | 2 | 0.500 | 0 | 0.000 | 0.0 |

- **"Found"** means among the notes Ask was given, at most 20. Cairn nearly always hands over 20 of the 29 notes, which makes finding the right one easy; the reciprocal rank says how high it came. Spotlight returns few notes or none.
- **Cairn's vectors** were made on the Mac, because the simulator has no `NLContextualEmbedding`.
- **Spotlight by meaning did not run by meaning.** Each search logged `Text embedding generation failed` (`com.apple.SpotlightEmbedding.EmbeddingModelError` -8005), so the row shows only its fallback, which matches words.
- **The searches were written by a rule, not a model**: the question itself, plus its words without common ones such as "what" and "my". Whoever wrote the rule had seen the questions. A real model could add synonyms, or write a worse search.
- For matching any of the words, the number of notes Spotlight returned was the number that contain one of them, for all 24 questions. It matched whole words only: "groceries" and "budget" are in none of the notes.
- Spotlight's tool sorted what it found by date, newest first, not by relevance.

### Speed
| Time to find the notes, median (slowest), ms | Ask questions | Extra questions |
|---|---|---|
| Cairn, Natural Language vectors, without embedding the question | 11.98 (30.13) | 11.59 (20.56) |
| Cairn, matching words | 11.43 (13.05) | 9.76 (13.15) |
| Spotlight, any of the words | 69.78 (110.11) | 71.57 (76.20) |
| Spotlight, by meaning (failing, as above) | 98.07 (1334.07) | 74.89 (99.07) |

These are **simulator figures, not iPhone figures**, and rough: other work had the 10-core Mac's load average at 410 when the run started and 336 when it ended. The model is a script that answers at once, so its own time is left out. A real model adds more with Spotlight, because it has to write the search first. Embedding a question took a median of 14.29 ms on the Mac.

**New notes reach Spotlight late.** The 29 notes took 58 s to become findable (56 to 118 s over three runs), and a search sent meanwhile waits for them. The simulator does this work at the lowest priority, so a phone should be faster; by how much was not measured.

### Complexity
| | Cairn's index | Core Spotlight |
|---|---|---|
| Code | chunks, vectors, an embedder, packing (`SearchIndex`, `Search`, `NoteChunker`, `Embedder`, `AskRetrieval`) | `SpotlightIndex` and `AskSpotlight`: 167 lines against 455 |
| Can be tested without Apple's model | yes | only that the tool is called and its finds are cited |
| Follows the token budget | yes | no, the tool decides how much it returns |
| Kept apart from other data | its own store | everything the app has indexed is searched; there is no filter |

## What was fixed on the way
- Changes to a note's title, summary or tags, by Enrichment or by hand, didn't reach Spotlight until the next launch.
- Notes in temporary stores, which tests use, were put in the device's real Spotlight index and never removed.
- Answers found through Spotlight had no citations. The last answer is now sent again if a note was found after its last words.
- Items could stay in Spotlight after their notes were gone: from older builds' temporary stores, or after a delete that Spotlight didn't carry out. Each launch now clears Cairn's own domain (`dev.cairn.notes`) and indexes the notes again. Before, a launch only added items.

Edits and deletions were checked against the simulator's real index as well as in unit tests.

## Not measured
- **Answer quality and citations with a real model.** The iOS 27.2 and 27.3 simulators here have no system model: `modelNotReady`, or available with a context size of 0. The macOS here is too old for `SpotlightSearchTool`, which needs macOS 27.
- **Anything on an iPhone.** The work was limited to the simulator.

## How to run it on an iPhone
From the repo root, with the phone unlocked:

```sh
TEST_RUNNER_CAIRN_EVALS=1 xcodebuild test -project app/Cairn.xcodeproj -scheme CairnEvals \
  -destination 'platform=iOS,id=<phone id>' DEVELOPMENT_TEAM=<team id> -allowProvisioningUpdates \
  SWIFT_OPTIMIZATION_LEVEL=-O 'PRODUCT_BUNDLE_IDENTIFIER=dev.anhvule.$(TARGET_NAME).evals' \
  -only-testing:CairnEvals/SpotlightComparisonTests
```

The last setting installs a second app with an index of its own. Without it the run stops if Cairn has notes in Spotlight, because the tool would find the real ones. Read the `EVAL` lines: `answers` has the scores and times with the real model. The run removes its own items (`dev.cairn.evals`) at the end.

## Consequences
- **A phone run could change this.** Look again if Spotlight's search by meaning ranks as well as Cairn's there and the model writes good searches: it would remove most of the indexing code.
- Every note is still copied to Spotlight, so notes also show in the system's own search. After a launch they are missing there until Spotlight has read them again, which took about a minute in the simulator (above).

## Related
- [#11](https://github.com/anhvule/cairn/issues/11), [decision 0011](0011-semantic-search.md): Cairn's index
