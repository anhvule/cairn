"""Compare the converted model with the original PyTorch one, on this Mac.

    uv run --group embedder python check_embedder.py

Also writes the reference token ids and vectors the Swift tests compare with.
"""

import argparse
import asyncio
import json
from pathlib import Path

import numpy as np
from coreai.runtime import AIModel, NDArray, SpecializationOptions
from sentence_transformers import SentenceTransformer

from convert_embedder import MODEL, OUT, REVISION

FIXTURE = (
    Path(__file__).parent.parent
    / "app/CairnCore/Tests/CairnCoreTests/Evals/sentence-embedder-reference.json"
)

SENTENCES = [
    "Buy oat milk and bananas",
    "What groceries did I note?",
    "We are overspending on cloud infra every month",
    "Any budget worries?",
    "Hiring plan: two engineers",
    "Dentist appointment Tuesday at 14:30, bring the X-ray.",
    "Don't forget: e-mail sam@example.com re: Q3 (final!) numbers... $1,250.00",
    "Café in Zürich, naïve résumé, Đà Nẵng, phở bò",
    "会议 at 3pm about the 東京 office, 서울 next",
    "Ship it 🚀 before Friday 👩‍💻",
    "Supercalifragilisticexpialidocious antidisestablishmentarianism pneumonoultramicroscopicsilicovolcanoconiosis",
    "tabs\tand\nnew lines\r\nand\u00a0odd\u200bspaces\ufffd",
    "“Smart quotes” — and dashes – and an ellipsis…",
    "a" * 120,
    " ".join(f"Item {n}: call the plumber about the kitchen sink." for n in range(1, 40)),
]


async def core_ai_vectors(asset: Path, ids: list[list[int]], options) -> np.ndarray:
    model = await AIModel.load(asset, options)
    function = model.load_function("main")
    descriptor = function.desc.input_descriptor("input_ids")
    dtype, length = descriptor.dtype, descriptor.shape[1]
    vectors = []
    for row in ids:
        padded = np.zeros((1, length), dtype=dtype)
        mask = np.zeros((1, length), dtype=dtype)
        padded[0, : len(row)] = row
        mask[0, : len(row)] = 1
        out = await function({"input_ids": NDArray(padded), "attention_mask": NDArray(mask)})
        vectors.append(out["embedding"].numpy().astype(np.float32)[0])
    return np.stack(vectors)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--asset", type=Path, default=OUT / "sentence.aimodel")
    parser.add_argument("--no-fixture", action="store_true")
    args = parser.parse_args()

    original = SentenceTransformer(MODEL, revision=REVISION, device="cpu")
    reference = original.encode(SENTENCES, normalize_embeddings=True)
    limit = original.max_seq_length
    ids = [original.tokenizer(s, truncation=True, max_length=limit)["input_ids"] for s in SENTENCES]

    converted = asyncio.run(core_ai_vectors(args.asset, ids, SpecializationOptions.default()))
    cosine = (reference * converted).sum(1) / np.linalg.norm(converted, axis=1)
    for sentence, row, value in zip(SENTENCES, ids, cosine):
        print(f"{value:.5f}  {len(row):3} tokens  {sentence[:60]!r}")
    print(f"min {cosine.min():.5f}  mean {cosine.mean():.5f}  over {len(SENTENCES)} sentences")

    if args.no_fixture:
        return
    vocab = original.tokenizer.get_vocab()
    names = {i: t for t, i in vocab.items()}
    used = sorted({i for row in ids for i in row} | {vocab["[UNK]"]})
    FIXTURE.write_text(
        json.dumps(
            {
                "model": f"{MODEL}@{REVISION}",
                "maxTokens": limit,
                "vocabulary": {names[i]: i for i in used},
                "cases": [
                    {"text": s, "ids": r, "embedding": [round(float(x), 6) for x in v]}
                    for s, r, v in zip(SENTENCES, ids, reference)
                ],
            },
            ensure_ascii=False,
        )
        + "\n"
    )
    print(f"wrote {FIXTURE.name}")


if __name__ == "__main__":
    main()
