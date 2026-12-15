# 0013 Core Spotlight comparison

## Decision

**Default Ask retrieval stays Cairn's own chunk index** (`AskRetrievalBackend.cairnIndex`). Core Spotlight is indexed in parallel for every note with text, and **`SpotlightSearchTool`** is available as an experimental Ask backend for comparison.

## Comparison (simulator / design review)

| | Cairn index | Core Spotlight + tool |
|---|-------------|------------------------|
| **Quality** | Passage-level cosine + keyword fallback; citations map to packed chunks | System-ranked items; tool-driven retrieval; no passage-level citations in v1 experiment |
| **Speed** | In-memory cosine; no extra framework hop | Index writes async; tool queries Spotlight pipeline (heavier) |
| **Complexity** | Chunk schema, embedder seam, `AskRetrieval` | `CSSearchableItem` upkeep + `_CoreSpotlight_FoundationModels` session wiring |

## Related

- [#13](https://github.com/anhvule/cairn/issues/13)
- [#11](https://github.com/anhvule/cairn/issues/11)