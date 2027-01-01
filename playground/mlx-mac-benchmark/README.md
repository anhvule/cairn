# The benchmark prompts on this Mac's GPU (issue #16)

Runs the four prompts of the app's benchmark with [spike 15's raw loop](../spike-15-mlx-loop/README.md), natively on a Mac.

It does not test the app's code. Apple's `LanguageModel` needs macOS 27, and on macOS 26.7.1 a program that uses it doesn't start:

```
dyld: Symbol not found: _$s16FoundationModels17GenerationOptionsV12samplingMode11temperature21maximumResponseTokens…
  (built for macOS 27.0 which is newer than running OS)
```

Needs the Metal Toolchain. From this folder:

```sh
xcodebuild build -scheme MacBenchmark -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath ../../build/dd-mac
../../build/dd-mac/Build/Products/Release/MacBenchmark ../../python/out/qwen3-1.7b-4bit 3 > mac.csv
```

Results: [benchmarks/mlx-16](../../benchmarks/mlx-16/README.md).
