"""Copy a quantized model folder with its bfloat16 numbers stored as float32.

MLX's CPU code has no fast path for bfloat16. The 4-bit weights are not changed,
and every bfloat16 value fits float32 exactly. Only for the CPU checks here.

    uv run --project python python playground/mlx-simulator-cpu/widen.py <model folder> <new folder>
"""

import shutil
import sys
from pathlib import Path

import mlx.core as mx

source, target = Path(sys.argv[1]), Path(sys.argv[2])
shutil.copytree(source, target, ignore=shutil.ignore_patterns("*.safetensors*"))
weights = mx.load(str(source / "model.safetensors"))
wide = {k: v.astype(mx.float32) if v.dtype == mx.bfloat16 else v for k, v in weights.items()}
for name, value in weights.items():
    assert mx.array_equal(wide[name].astype(value.dtype), value), name
mx.save_safetensors(str(target / "model.safetensors"), wide, metadata={"format": "mlx"})
print(f"{sum(v.dtype == mx.bfloat16 for v in weights.values())} of {len(weights)} tensors widened")
