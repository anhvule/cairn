# 0004: Test the language model with a scripted `LanguageModel` fake

**Date:** 2026-12-10 · **Status:** accepted

## Context
Every model-dependent test needs scripted output. The spec hoped a fake could conform to Apple's `LanguageModel` protocol, with a Cairn-owned protocol as the fallback. Spike [#3](https://github.com/anhvule/cairn/issues/3) tried it on the iOS 27.2 simulator (`playground/spike-3-language-model/`).

## Options
1. A scripted fake conforming to `LanguageModel`, injected as `any LanguageModel`.
2. A minimal Cairn-owned protocol at the same injection point.

## Decision
Option 1. The fake returned streamed text, a `@Generable` result, a context-overflow error and a guardrail violation through a real `LanguageModelSession`.

`LanguageModel` covers generation only. Availability, `contextSize` and `tokenCount(for:)` are on `SystemLanguageModel`, so CairnCore takes them as separate values beside the model:

- **availability:** a closure returning Cairn's availability state. The app reads `SystemLanguageModel.default.availability`; a test returns any state, including each unavailable one.
- **context budget:** the context size and a token-counting function. The app uses the system model's; a test passes small numbers to force trimming.

These are values, not a backend protocol.

## Consequences
- Tests run the real session code, including `@Generable` decoding, with no model.
- The fake alone can't express "unavailable"; the availability value does.
- Each new backend (MLX in week 6) must supply its own availability and context budget.
- Streamed snapshots lag the executor and can repeat, so tests check the final text and that partial text is a prefix of it, not an exact sequence. A partial snapshot is only likely on a long, paced reply, and a fake that pauses until one arrives can hang.
- Tool calls work through the fake ([#7](https://github.com/anhvule/cairn/issues/7)): it declares `.toolCalling`, sends a call, and on the next turn reads the tool output from the transcript.
- Not checked yet: whether the lag is the same on a device.
