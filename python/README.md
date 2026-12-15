# Core AI sentence embedder

Converts a small sentence-embedding checkpoint for Cairn's optional `CoreAIEmbedder` ([#17](https://github.com/anhvule/cairn/issues/17)).

## Steps

1. Export a Hugging Face sentence model (for example `all-MiniLM-L6-v2`) to TorchScript.
2. Run Apple's `coreai-torch` conversion to Core ML (float16).
3. Compress with `coreai-opt` for on-device size.
4. Copy the resulting `sentence.mlpackage` onto the device at  
   `Documents/embeddings/sentence.mlpackage`.
5. In Cairn **Advanced → Semantic search**, choose **Core AI sentence model**. The index rebuilds automatically.

Exact CLI flags depend on the Xcode beta toolchain; keep the commands you used in this folder when you run them on a Mac with Core AI tools installed.

## Compare with NLContextualEmbedding

After re-indexing, run Ask eval retrieval cases twice (NL vs Core AI) and compare citation hits plus `search` latency in Instruments. Decision record `0017` records which embedder stays the default.