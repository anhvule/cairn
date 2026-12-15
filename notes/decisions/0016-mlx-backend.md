# 0016 MLX backend picker

## Decision

Advanced settings choose **Apple Intelligence** (`SystemLanguageModel`) or **MLX** (weights under `Documents/models/<folder>`). Cairn does not define its own backend protocol; everything goes through `LanguageModel`.

Until device weights are installed, MLX selection uses an unavailable stub so Capture and search still work and the UI explains what is missing ([#19](https://github.com/anhvule/cairn/issues/19)).

Benchmark and eval runners record the stored backend name.

## Related

- [#16](https://github.com/anhvule/cairn/issues/16)
- Spike: `playground/spike-15-mlx-loop`