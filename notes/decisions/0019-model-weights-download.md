# 0019 Managing downloaded model weights

## Decision

MLX weights for **Qwen3 1.7B (4-bit and 8-bit)** are listed in `model-weights-catalog.json` with disk and memory figures from `benchmarks/spike-15/README.md`. Nothing is bundled in the app.

Until a row has a real **`downloadURL`** or hosted **`assetPackID`** in that catalog, Advanced settings shows download size, estimated memory, and *“The weight archive is not published yet.”* — no Download button and no call into Background Assets.

**Safe memory rule:** reject download when `estimatedMemoryBytes` exceeds **45% of `ProcessInfo.processInfo.physicalMemory`** read at runtime. On an 8 GB iPhone 15 Pro Max both catalog models fit; larger estimates are blocked with an explanation in Advanced settings.

**When a source is configured:** `BackgroundAssetsModelDownloader` uses `AssetPackManager` for managed packs or `BAURLDownload` for a self-hosted archive URL (weight bytes only, never note content). Completed archives land under `Documents/models/<id>` for `MLXLanguageModelLoader`. The app declares Background Assets app group `group.dev.anhvule.cairn`; a separate Background Download extension target is still required on device for downloads to continue reliably while backgrounded — not wired in this repo yet.

**Tests:** inject `FixtureModelWeightsDownloader`; no multi-gigabyte downloads in CI. Live Background Assets against a hosted pack or URL is device-only.

## Related

- [#19](https://github.com/anhvule/cairn/issues/19)
- [#16](https://github.com/anhvule/cairn/issues/16)