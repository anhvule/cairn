# Checking the MLX backend without an iPhone (issue #16)

MLX can't start on a simulator. `build.sh` builds Cairn's tests against a private copy of MLX with one step removed, which is enough to run the real model on the Mac's CPU, through Apple's `LanguageModelSession` and Cairn's own Ask and Enrichment. The app never uses this copy.

It says whether the code works and how good the answers are. **It says nothing about speed or memory on a phone.**

## What stops stock MLX

Tried on 2026-12-31 with mlx-swift 0.33.1, iPhone 18 Pro simulator, iOS 27.3 (24C64), MacBookPro18,1, macOS 26.7.1, Xcode 27.3. Adding three numbers was enough, on the GPU and on the CPU alike.

1. The simulator's GPU has no `architecture`, and MLX reads its name (`mlx/backend/metal/device.cpp:687`). A Debug build stops with:

   ```
   libc++ Hardening assertion __s != nullptr failed: basic_string(const char*) detected nullptr
   Child process terminated with signal 6: Abort trap
   ```
2. With `MLX_METAL_GPU_ARCH=applegpu_g13s` set, MLX gets past that and stops at the heap it makes at startup:

   ```
   -[MTLSimDevice newHeapWithDescriptor:]:1226: failed assertion `MTLStorageModePrivate is required for heaps'
   Child process terminated with signal 6: Abort trap
   ```

Both end the process, so Swift can't catch them. `build.sh` leaves out that heap. The GPU itself was not tried further: it reports only the Apple2 family.

## Run it

Needs the Metal Toolchain and the weights in `python/out/` (`python/quantize.sh`, or the same files from [mlx-community/Qwen3-1.7B-4bit](https://huggingface.co/mlx-community/Qwen3-1.7B-4bit), revision `3b1b1768`, which is what the saved results used). From the repo root:

```sh
playground/mlx-simulator-cpu/build.sh <simulator id>
uv run --project python python playground/mlx-simulator-cpu/widen.py \
  python/out/qwen3-1.7b-4bit python/out/qwen3-1.7b-4bit-float32

# test: enrichment, ask, benchmark or loadFailures
TEST_RUNNER_MLX_METAL_GPU_ARCH=applegpu_g13s \
TEST_RUNNER_CAIRN_MLX_MODEL="$PWD/python/out/qwen3-1.7b-4bit-float32" \
xcodebuild test-without-building -project app/Cairn.xcodeproj -scheme Cairn -configuration Release \
  -destination 'id=<simulator id>' -parallel-testing-enabled NO \
  -clonedSourcePackagesDirPath build/mlx-cpu-packages -derivedDataPath build/dd-mlx-cpu \
  '-only-testing:CairnCoreTests/MLXModelEvalTests/<test>()'
```

`widen.py` makes the CPU runs bearable. The 4-bit weights stay as they are, but the `bfloat16` numbers beside them are stored as `float32`, because MLX's CPU code multiplies `bfloat16` one number at a time. The model then calculates in `float32` instead of `bfloat16`, so a reply can differ slightly from the phone's.

An Enrichment case took 3–6 minutes, and a test stops after 60. Add `TEST_RUNNER_CAIRN_EVAL_CASES=1-5` to run some of them; each result is printed as soon as it is scored.

Read the lines that start with `EVAL` or `CSV`. Results: [benchmarks/mlx-16](../../benchmarks/mlx-16/README.md).
