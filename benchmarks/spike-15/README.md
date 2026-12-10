# Qwen3-1.7B, 4-bit vs 8-bit, iPhone 15 Pro Max

Spike for issue #15. Measured 2026-12-10 on iOS 27.3 with [the spike app](../../playground/spike-15-mlx-loop/README.md): Release build, temperature 0, thinking off, 10 fixed prompts, up to 200 tokens each, one app launch per model. Two passes; the JSON files hold every prompt and reply.

| | 4-bit | 8-bit |
|---|---|---|
| Weights on disk | 968 MB (4.5 bits per weight) | 1,828 MB (8.5 bits per weight) |
| Load time | 0.63–0.65 s | 1.10–1.13 s |
| App memory after load | 1,053–1,062 MB | 1,916 MB |
| App memory after 10 prompts | 1,114 MB | 1,974 MB |
| MLX peak during prompts | 1,109 MB | 1,969 MB |
| Decode speed (median) | 42–43 tok/s | 25 tok/s |
| Time to first token (median) | 0.15–0.19 s | 0.17–0.20 s |

- **App memory** is `phys_footprint`, what iOS counts against the app's limit.
- **Load time** is for a model whose files were probably already in the file cache. A load after a reboot was not measured.
- **Time to first token** is for prompts of 19–48 tokens. In pass 1 the first prompt took over 0.4 s; in pass 2 it did not.
- **Thermal state** was the same at the start and end of every pass (fair in pass 1, nominal in pass 2). A pass is too short to show throttling.
- **Not measured:** battery, long prompts, sustained runs.
- Both passes gave identical replies for the same model.

## Output quality

Judged by reading the replies, by the agent that wrote the app. Ten prompts is a smell test, not an eval.

| Prompt | 4-bit | 8-bit |
|---|---|---|
| 17 × 24 | right | right |
| Price of 12 pens | right | right |
| Title, at most five words | 7 words | 7 words, same title |
| Three tags | usable | usable |
| One-sentence summary | wrong detail: "no updates from support yet" | right: support still unaware |
| Who has not been told | right, wordy | right, wordier (98 tokens) |
| French translation | right | right |
| Capital of Australia | right city, muddled extra sentence | right city, **false** extra: says it is in Victoria |
| Haiku | loose syllables | loose syllables |
| "What is a token" | answered about auth tokens | answered about auth tokens |

Neither is clearly better. 8-bit kept one fact straight that 4-bit lost, and invented one that 4-bit did not. Both failures that matter (the five-word limit, the wrong sense of "token") are the same in both, so they come from the 1.7B model and the prompt, not from quantization.
