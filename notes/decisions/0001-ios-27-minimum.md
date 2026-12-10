# 0001: Minimum iOS version is 27

**Date:** 2026-12-10 · **Status:** accepted

## Context
The plan first targeted iOS 26+. Research on WWDC26 showed that the current on-device AI tools need iOS 27: Core AI (replacing Core ML for neural models), the `LanguageModel` protocol (including `MLXLanguageModel`), the system tools (`OCRTool`, `SpotlightSearchTool`), image `Attachment`, `DynamicProfile` and the Evaluations framework.

## Options
1. iOS 26+, with `#available(iOS 27, *)` checks around the new features.
2. iOS 27+.

## Decision
iOS 27+. iOS 27 has been out for three months, and the learning goal is the current tools. Supporting two code paths would double the work for little benefit.

## Consequences
- The fallback for when Apple Intelligence is unavailable is still required (off, unsupported device, model downloading).
- Can't show how to support iOS 26. Revisit only if a target employer requires it.
