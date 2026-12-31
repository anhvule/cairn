# Python tools

One `uv` environment, versions pinned in `uv.lock`. Everything made here goes to `out/`, which git ignores.

- `quantize.sh`: MLX weights for the open language model ([#15](https://github.com/anhvule/cairn/issues/15)).
- The rest: the Core AI sentence embedder ([#17](https://github.com/anhvule/cairn/issues/17)), below.

## Core AI sentence embedder

`CoreAIEmbedder` runs [all-MiniLM-L6-v2](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2) (Apache 2.0). These are the commands that were run on 2026-12-31, on a Mac with macOS 26.7.1 and Xcode 27.3, from this folder.

### 1. Convert and compress

```sh
uv run --group embedder python convert_embedder.py
```

Downloads the checkpoint at a pinned revision, converts it with `coreai-torch` 0.4.4 with 16-bit weights, and compresses the weights to 8 bits with `coreai-opt` 0.6.0. The result is `out/embedder/sentence.aimodel` (22.8 MB; 45.0 MB before compression) and the `vocab.txt` its tokenizer needs.

The model takes `input_ids` and `attention_mask`, both int32 `[1, 256]`, and gives `embedding`, float16 `[1, 384]`, already mean-pooled and normalised. 256 tokens is the original's own limit; longer text is cut.

### 2. Check it against the original

```sh
uv run --group embedder python check_embedder.py
```

Runs the converted model with Core AI's Python runtime (`coreai.runtime`) on the Mac and prints the cosine similarity with the original PyTorch model for 15 sentences: lowest 0.99849, mean 0.99939. Without the 8-bit step (`convert_embedder.py --no-compress`) the lowest was 0.99995.

It also rewrites `sentence-embedder-reference.json`, the token ids and vectors the Swift tests compare with.

### 3. Compare it with Natural Language

```sh
./compare_embedders.sh <simulator id>
```

Decision [0017](../notes/decisions/0017-core-ai-embedder.md) has the results and what they don't cover. The simulator can run neither model, so the script embeds the texts on the Mac and ranks them with Cairn's search in the simulator.

### 4. Use it on an iPhone

**Not run yet.** Core AI's Swift framework is in the iPhone SDK and in macOS 27, not in the simulator. With Cairn installed and the phone unlocked:

```sh
for f in sentence.aimodel vocab.txt; do
  xcrun devicectl device copy to --device <phone id> \
    --domain-type appDataContainer --domain-identifier dev.anhvule.Cairn \
    --source out/embedder/$f --destination Documents/embeddings/$f
done
```

Then choose **Core AI sentence model** in Advanced → Semantic search. The index rebuilds. If a file is missing, that screen names it.
