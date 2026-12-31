# 0006: How Enrichment quality is evaluated

**Date:** 2026-12-11 · **Status:** accepted

## Context
A prompt or model change can make titles and tags worse without any test failing ([#6](https://github.com/anhvule/cairn/issues/6)). The check has to run on the real model, on a phone, and again on any other backend.

## Options
Score with a second model as judge, or with code against expected words. Run from the package tests, or from a target hosted in the app.

## Decision
- **20 sample notes** in [`EnrichmentCases.swift`](../../app/CairnCore/Tests/CairnCoreTests/Evals/EnrichmentCases.swift), each with the words its title and tags should contain and the tags already in use elsewhere.
- **Scored by code**, as an `Evaluations` framework `Evaluation`. A model judge would be the same small model marking its own work, and its scores would move between runs for a second reason.
- **A backend is a model plus its context budget** (`EnrichmentBackend`), so another model is scored by passing a different one.
- **A refusal or a note that can't be filed scores zero.** The framework otherwise leaves a failed sample out of the averages, which would raise them.
- **Two ways to run.** The package tests include the real run, off unless `CAIRN_EVALS=1`. A phone can't host package tests, so the `CairnEvals` target in the Xcode project compiles the same files inside the app.

## How to run
From the repo root, on a simulator:

```sh
TEST_RUNNER_CAIRN_EVALS=1 xcodebuild test -project app/Cairn.xcodeproj -scheme CairnEvals \
  -destination 'platform=iOS Simulator,id=<simulator id>'
```

On a phone, first sign in to Xcode (Settings > Apple Accounts), keep the phone unlocked, then:

```sh
TEST_RUNNER_CAIRN_EVALS=1 xcodebuild test -project app/Cairn.xcodeproj -scheme CairnEvals \
  -destination 'platform=iOS,id=<phone id>' DEVELOPMENT_TEAM=<team id> -allowProvisioningUpdates
```

Read the lines that start with `EVAL`: the averages, then every case that lost points and what it got.

## Consequences
- On a phone the run launches Cairn itself, which opens the real note store and enriches any note still pending, with whatever prompt is being tried. Run it when no note is waiting.
- Word matching misses a good synonym that isn't listed, and a short word can match an unrelated one ("over" matches "overview"). Read the outputs before believing a change.
- The model's output varies between runs. Compare averages of three runs.
- The summary is not scored.
- A simulator whose context size reads 0 has no model assets; the run stops and says so.
