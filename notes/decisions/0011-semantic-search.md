# 0011 Semantic search

## Decision

Semantic search lives in **CairnCore**: chunking, `Embedder`, cosine index, keyword fallback, and `CairnEngine.search(_:)`. The list UI uses `.searchable` and shows each hit's passage.

## Schema

**Version 4** adds `ChunkRecord` (passage, vector blob, embedder id/version). Notes are unchanged from version 3. Photo notes on **PR #30** also introduce a version 4 with images; when that lands, this branch should be rebased so chunks and images share one schema version (likely version 5).

## Embedder

- Protocol: id, version, dimension, batch `embed`.
- Default: `NLContextualEmbedding` (English), averaged token vectors per chunk.
- Tests: `FakeEmbedder` (deterministic bag-of-hashed-words).
- Unavailable embedder: factory returns `nil` → keyword search only.

## Indexing

Paragraph chunking with an 80-word cap and 8-word overlap. Re-index on capture, text edit, transcription complete, and delete. Mismatched embedder metadata in the store is wiped on open, then notes are indexed again.

## Related

- [#11](https://github.com/anhvule/cairn/issues/11)
- [#12](https://github.com/anhvule/cairn/issues/12) (Ask v1 citations) builds on this index.