# Domain Docs

How the engineering skills should use this repo's domain documentation when exploring the codebase.

## Before exploring, read these

- **`CONTEXT.md`** at the repo root: the glossary of domain terms (Note, Capture, Enrichment, Chunk, Embedder, Index, Ask, Backend, Benchmark run, and so on).
- **`notes/decisions/`**: this repo's decision records (ADRs). Read the ones that touch the area you're about to work in. New records use `notes/_templates/decision.md` and are numbered `NNNN-kebab-title.md`.

If any of these don't exist, **proceed silently**. Don't flag that they're missing, and don't suggest creating them up front. The `/domain-modeling` skill (reached via `/grill-with-docs` and `/improve-codebase-architecture`) creates them when terms or decisions actually get settled. Until `CONTEXT.md` exists, the glossary in `notes/specs/cairn.md` ("Further Notes") is the source of terms; seed `CONTEXT.md` from it.

## File structure

Single-context repo:

```
/
├── CONTEXT.md
├── PLAN.md
├── notes/
│   ├── decisions/          ← decision records (instead of docs/adr/)
│   │   ├── 0001-ios-27-minimum.md
│   │   └── 0002-mlx-as-open-model-runtime.md
│   └── specs/
└── app/
```

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term exactly as `CONTEXT.md` defines it. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal. Either you're inventing language the project doesn't use (reconsider), or there's a real gap (note it for `/domain-modeling`).

## Flag decision-record conflicts

If your output contradicts an existing decision record, say so explicitly rather than silently overriding it:

> _Contradicts 0002 (MLX as the open-model runtime), but worth reopening because…_
