# 0003: Private Cloud Compute is researched, not built

**Date:** 2026-12-10 · **Status:** accepted

## Context
`PrivateCloudComputeLanguageModel` (iOS 27) has a 32K context and reasoning, compared with the ~4K on-device model. It needs an entitlement.

## Options
1. Leave it out entirely.
2. Research it and document when to hand off to it.
3. Build it as a fallback for long chats with my notes.

## Decision
Option 2. The project's point is on-device, and the entitlement adds setup work. The interview-worthy part is knowing *when* to hand off from the on-device model, and I can show that in writing.

## Consequences
- In week 4, document where chat with my notes hits the 4K limit.
- Week 7's comparison covers Private Cloud Compute.
