# 0017 Core AI embedder optional

## Decision

**Default embedder:** `NLContextualEmbedding` via `NLEmbedder`. It needs no manual conversion, ships with the OS, and is already strong for short personal notes.

**Optional:** `CoreAIEmbedder` loads `Documents/embeddings/sentence.mlpackage` after Mac-side `coreai-torch` / `coreai-opt` conversion ([#17](https://github.com/anhvule/cairn/issues/17)). Choosing it in Advanced settings triggers a full re-index.

Switch to Core AI when you have a tuned sentence model and measured better Ask retrieval on your eval set; keep NL as the default for everyone else.