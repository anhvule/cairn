# 0002: MLX Swift is the one open-model runtime to build with

**Date:** 2026-12-10 · **Status:** accepted

## Context
I want to run an open LLM next to Apple's AFM 3 Core and compare them. The candidates are MLX Swift, llama.cpp, ExecuTorch, LiteRT and ONNX Runtime. With 4–6 h/week there's only time to build with one.

## Options
1. MLX Swift (`mlx-swift-lm`)
2. llama.cpp (GGUF)
3. ExecuTorch / LiteRT / ONNX Runtime (cross-platform)

## Decision
MLX Swift:
- It's native to Swift and backed by Apple.
- Memory works well on Apple silicon.
- iOS 27 provides `MLXLanguageModel`, which plugs into Foundation Models' `LanguageModel` protocol, so it can swap in for Apple's model.

The others are covered in the week 7 one-page comparison instead: [On-device runtimes Cairn did not build with](../concepts/on-device-runtimes.md).

## Consequences
- No hands-on experience with GGUF or cross-platform runtimes. Fine, because the goal is to stay an iOS engineer rather than move into mobile ML engineering.
