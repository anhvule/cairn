"""Embed texts.json with the converted model on this Mac, for compare_embedders.sh."""

import asyncio
import json
import sys
import time
from pathlib import Path

import numpy as np
from coreai.runtime import AIModel, NDArray
from transformers import AutoTokenizer

from convert_embedder import MODEL, OUT, REVISION


def report(what: str, times: list[float]):
    times = sorted(t * 1000 for t in times)
    print(
        f"EVAL speed,core-ai,{what},runs,{len(times)},"
        f"median_ms,{times[len(times) // 2]:.2f},max_ms,{times[-1]:.2f}"
    )


async def main(directory: Path):
    texts = json.loads((directory / "texts.json").read_text())
    tokenizer = AutoTokenizer.from_pretrained(MODEL, revision=REVISION)

    async def load():
        return (await AIModel.load(OUT / "sentence.aimodel")).load_function("main")

    async def embed(function, text: str) -> np.ndarray:
        length = function.desc.input_descriptor("input_ids").shape[1]
        tokens = tokenizer(text, truncation=True, max_length=length, padding="max_length")
        inputs = {
            name: NDArray(np.array([tokens[name]], dtype=np.int32))
            for name in ("input_ids", "attention_mask")
        }
        return (await function(inputs))["embedding"].numpy()[0].astype(np.float32)

    async def timed(what: str, runs: int, work):
        times = []
        for run in range(runs):
            start = time.perf_counter()
            await work(run)
            times.append(time.perf_counter() - start)
        report(what, times)

    async def load_and_embed(_):
        await embed(await load(), "hello")

    await timed("load-and-embed-one", 5, load_and_embed)
    function = await load()
    await embed(function, "hello")
    for what, group, passes in (("question", "questions", 5), ("80-words", "passages", 3)):
        batch = texts[group]
        await timed(
            f"embed-{what}", len(batch) * passes, lambda run: embed(function, batch[run % len(batch)])
        )

    everything = texts["notes"] + texts["questions"]
    vectors = [[float(x) for x in await embed(function, text)] for text in everything]
    (directory / "core-ai.json").write_text(json.dumps({"texts": everything, "vectors": vectors}))


asyncio.run(main(Path(sys.argv[1])))
