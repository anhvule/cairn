#!/bin/sh
# Download one model and convert it to 4-bit and 8-bit MLX weights in python/out/ (git-ignored).
set -eu
cd "$(dirname "$0")"
MODEL="${1:-Qwen/Qwen3-1.7B}"
NAME=$(basename "$MODEL" | tr '[:upper:]' '[:lower:]')
for BITS in 4 8; do
  uv run mlx_lm.convert --hf-path "$MODEL" -q --q-bits "$BITS" --mlx-path "out/$NAME-${BITS}bit"
done
du -sk out/*
