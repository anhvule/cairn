#!/bin/sh
# Download one model and convert it to 4-bit and 8-bit MLX weights in python/out/ (git-ignored).
set -eu
cd "$(dirname "$0")"
MODEL="${1:-Qwen/Qwen3-1.7B}"
NAME=$(basename "$MODEL" | tr '[:upper:]' '[:lower:]')
for BITS in 4 8; do
  OUT="out/$NAME-${BITS}bit"
  # mlx_lm refuses to overwrite, so skip a finished one and let a rerun make the rest.
  if [ -f "$OUT/config.json" ]; then
    echo "$OUT already exists, skipping"
    continue
  fi
  uv run mlx_lm.convert --hf-path "$MODEL" -q --q-bits "$BITS" --mlx-path "$OUT"
done
du -sk out/*
