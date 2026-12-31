# Spike: the raw MLX loop and quantization (issue #15)

Throwaway code. Nothing here is imported by the app.

A SwiftUI app that loads a model folder with `MLXLLM` and generates text with a hand-written token loop.

| File | What to read it for |
|---|---|
| `Sources/MLXLoop/Loop.swift` | Load, chat template, tokenize, `TokenIterator`, end tokens, detokenize |
| `Sources/MLXLoop/LocalTokenizer.swift` | The tokenizer protocol `mlx-swift-lm` 3.x asks you to implement |
| `Sources/MLXLoop/Bench.swift` | The fixed prompts and the memory numbers |
| `LoopApp/` | The app: pick a model, type a prompt, Generate |

The app has no network code. Weights are made on the Mac and copied over USB.

## Run it

Needs a real iPhone (MLX does not run on the simulator) and Xcode's Metal Toolchain:

```sh
xcodebuild -downloadComponent MetalToolchain   # once, about 840 MB
```

1. Make the weights, from the repo root: `./python/quantize.sh` (about 4 GB download, results in `python/out/`).
2. Open `LoopApp/LoopApp.xcodeproj`, pick your team under Signing & Capabilities, select the phone and Run.
3. Copy each model to the phone, from `python/out/`:

   ```sh
   xcrun devicectl device copy to --device <udid> \
     --domain-type appDataContainer --domain-identifier dev.cairn.mlxloop \
     --source qwen3-1.7b-4bit --destination Documents/models/qwen3-1.7b-4bit
   ```

4. Relaunch the app, pick the model and tap Generate.

To benchmark, launch with `-bench <folder>` (use the Release configuration, which is the default). Keep the phone unlocked. It writes `Documents/bench-<folder>.json`:

```sh
xcrun devicectl device process launch --device <udid> --console --terminate-existing \
  dev.cairn.mlxloop -- -bench qwen3-1.7b-4bit
```

Results: [benchmarks/spike-15/](../../benchmarks/spike-15/).
