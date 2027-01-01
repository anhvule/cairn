# Cairn

A private "second brain" for iPhone. Capture notes by text, voice or photo. Cairn transcribes, reads text in photos, tags, searches by meaning, and answers questions about your notes. **Everything runs on the device.**

> 🚧 Work in progress: an 8-week learning project on on-device AI for iOS. See [PLAN.md](PLAN.md).

## Stack

Foundation Models (AFM 3 Core) · Speech · Vision / VisionKit · Natural Language · Core AI · MLX Swift · iOS 27+

## Demo

_Coming in week 8._

## Benchmarks (iPhone 15 Pro Max)

_Coming in weeks 5–6. Apple's on-device model vs MLX models: time to first token, tokens/s, peak memory, thermal state._

| Model | Quantization | Time to first token | Tokens/s | Peak memory |
|---|---|---|---|---|
| | | | | |

## Repo layout

| Path | Contents |
|---|---|
| `app/` | The Xcode project. Building it needs Xcode's Metal Toolchain: `xcodebuild -downloadComponent MetalToolchain` |
| `playground/` | Throwaway experiments |
| `python/` | `uv` environment: `mlx-lm`, `coreai-torch`, `coreai-opt` |
| `benchmarks/` | Raw results (CSV) and charts |
| `notes/log/` | Weekly learning log |
| `notes/concepts/` | ML concepts in my own words |
| `notes/decisions/` | Decision records |
| `docs/testflight.md` | How a build gets to TestFlight |
