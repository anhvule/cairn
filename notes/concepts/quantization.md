# Quantization

> Draft written by the agent from the spike's measurements. Rewrite it in your own words (PLAN.md).

**One sentence:** Quantization stores each of a model's weights in fewer bits, trading some precision for a model that is smaller and faster to read.

## How it works (intuition, no maths needed)

A model is mostly a very large pile of numbers (weights). Training produces them as 16-bit values. Quantization cuts them into small groups and, for each group, keeps a scale and an offset. Each weight is then a small integer saying where it sits in its group's range: 16 levels at 4-bit, 256 at 8-bit.

`mlx-lm` used groups of 64 weights. The scales and offsets cost extra, which is why "4-bit" came out at 4.5 bits per weight and "8-bit" at 8.5.

The weights stay quantized in memory. MLX unpacks each group as it multiplies.

## Why it matters on an iPhone

Qwen3-1.7B on a 15 Pro Max ([numbers](../../benchmarks/spike-15/README.md)):

- **Memory:** 1.1 GB at 4-bit against 2.0 GB at 8-bit. iOS kills an app that passes its memory limit, so this decides which models are possible at all.
- **Speed:** 43 tok/s against 25 tok/s. To write one token the chip reads every weight once, so generation is limited by how fast memory can be read. Weights × speed is nearly the same for both: 0.97 GB × 43 = 42 GB/s, and 1.83 GB × 25 = 45 GB/s. Two very different file sizes giving about the same GB/s is the sign that memory speed is the limit.
- **Download and storage:** half the size.
- **Time to first token** barely changed for short prompts.
- **Heat and battery:** not measured. Less data moved per token should help.
- **Quality:** ten prompts showed no clear difference. That does not mean there is none: an eval with many cases is how to know.

## Where I hit it in Cairn

The week 6 spike (issue #15). The MLX backend (issue #16) should start from a 4-bit model.

## Interview answer (30 seconds)

"Quantization stores weights in 4 or 8 bits instead of 16. On a phone it matters twice: the model has to fit under the app's memory limit, and generation speed is bound by memory bandwidth, so smaller weights are also faster. On a 15 Pro Max, a 1.7B model went from 25 to 43 tokens a second and from 2 GB to 1.1 GB going from 8-bit to 4-bit. The cost is precision, which you measure with an eval on your own task rather than assume."

## Sources

- [mlx-lm](https://github.com/ml-explore/mlx-lm) 0.32.2, `mlx_lm.convert -q`
- [Spike code](../../playground/spike-15-mlx-loop/README.md) and [results](../../benchmarks/spike-15/README.md)
