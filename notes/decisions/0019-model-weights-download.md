# 0019 Managing downloaded model weights

## Decision

MLX weights for **Qwen3 1.7B (4-bit and 8-bit)** are listed in `model-weights-catalog.json` with disk and memory figures from `benchmarks/spike-15/README.md`. Nothing is bundled in the app.

**Safe memory rule:** reject download when `estimatedMemoryBytes` exceeds **45% of `ProcessInfo.processInfo.physicalMemory`** read at runtime. On an 8 GB iPhone 15 Pro Max both catalog models fit; larger estimates are blocked with an explanation in Advanced settings.

**Background Assets source:** managed asset packs `CairnQwen34bit` and `CairnQwen38bit` (Apple-hosted on device builds). Self-hosted manifest for development and `BAURLDownload` fallbacks:

`https://raw.githubusercontent.com/anhvule/cairn/main/app/ModelWeights/hosted-manifest.json`

Archive URLs referenced there (weight bytes only, never note content):

- `https://github.com/anhvule/cairn/releases/download/model-weights-v1/qwen3-1.7b-4bit.tar`
- `https://github.com/anhvule/cairn/releases/download/model-weights-v1/qwen3-1.7b-8bit.tar`

Releases are provisioned outside git; the app copies unpacked weights into `Documents/models/<id>` for `MLXLanguageModelLoader`.

**Background continuation:** `BADownloadManager` plus shared app group `group.dev.anhvule.cairn`. A Background Downloader extension target (`app/CairnBackgroundDownloader/`) is the device-side companion for managed packs.

**Tests:** inject `FixtureModelWeightsDownloader`; no multi-gigabyte downloads in CI. End-to-end Background Assets against Apple hosting is device-only.

## Related

- [#19](https://github.com/anhvule/cairn/issues/19)
- [#16](https://github.com/anhvule/cairn/issues/16)