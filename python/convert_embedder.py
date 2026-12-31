"""Convert all-MiniLM-L6-v2 to a compressed Core AI model for Cairn's CoreAIEmbedder.

    uv run --group embedder python convert_embedder.py

Writes out/embedder/sentence.aimodel and out/embedder/vocab.txt (git-ignored).
"""

import argparse
import shutil
from pathlib import Path

import coreai_torch
import torch
from coreai.runtime import AIModelAssetMetadata
from coreai_opt.casting import cast_to_16_bit_precision
from coreai_opt.coreai_utils import DType, quantize_weights
from huggingface_hub import hf_hub_download
from transformers import AutoModel

MODEL = "sentence-transformers/all-MiniLM-L6-v2"
REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"
OUT = Path(__file__).parent / "out" / "embedder"


class SentenceEmbedder(torch.nn.Module):
    """The encoder plus the mean pooling and normalising the checkpoint is used with."""

    def __init__(self, encoder: torch.nn.Module):
        super().__init__()
        self.encoder = encoder

    def forward(self, input_ids: torch.Tensor, attention_mask: torch.Tensor) -> torch.Tensor:
        hidden = self.encoder(input_ids=input_ids, attention_mask=attention_mask).last_hidden_state
        weights = attention_mask.unsqueeze(-1).to(hidden.dtype)
        mean = (hidden * weights).sum(1) / weights.sum(1)
        return torch.nn.functional.normalize(mean, dim=-1)


def convert(length: int, compress: bool):
    encoder = AutoModel.from_pretrained(MODEL, revision=REVISION, attn_implementation="sdpa")
    model = SentenceEmbedder(encoder).eval()
    example = (torch.ones(1, length, dtype=torch.int32), torch.ones(1, length, dtype=torch.int32))
    with torch.no_grad():
        exported = torch.export.export(model, example)
    exported = exported.run_decompositions(coreai_torch.get_decomp_table())
    cast_to_16_bit_precision(exported)
    program = (
        coreai_torch.TorchConverter()
        .add_exported_program(
            exported, input_names=["input_ids", "attention_mask"], output_names=["embedding"]
        )
        .to_coreai()
    )
    return quantize_weights(program, dtype=DType.INT8) if compress else program


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--length", type=int, default=256, help="tokens per text, padded or cut")
    parser.add_argument("--no-compress", action="store_true", help="stop at 16-bit weights")
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    asset = args.out / "sentence.aimodel"
    if asset.exists():
        shutil.rmtree(asset)
    metadata = AIModelAssetMetadata()
    metadata.license = "Apache-2.0"
    metadata.model_description = f"{MODEL}@{REVISION}"
    convert(args.length, not args.no_compress).save_asset(asset, metadata)
    shutil.copy(hf_hub_download(MODEL, "vocab.txt", revision=REVISION), args.out / "vocab.txt")
    size = sum(f.stat().st_size for f in asset.rglob("*") if f.is_file())
    print(f"{asset}: {size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
