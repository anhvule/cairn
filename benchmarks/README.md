# Benchmark results

What each column means, and why, is in [decision 0014](../notes/decisions/0014-benchmark-measurements.md). An empty field was not measured. Files saved before `reasoning_tokens` was added don't have that column.

**No iPhone run has been made.** The files below come from the iOS simulator, so speed is the Mac's, and heat and battery are absent. Do not read them as iPhone results. [spike-15](spike-15/README.md) holds the only iPhone numbers so far, for an MLX model in a separate app.

**MLX backend:** [mlx-16](mlx-16/README.md) holds its checks on a Mac, the evals, and the commands for the Apple vs MLX comparison on a phone.

## Simulator, 2026-12-31

iPhone 18 Pro simulator, iOS 27.3 (24C64), on a MacBookPro18,1 (Apple M1 Pro, 32 GB, macOS 26.7.1), Xcode 27.3, Release build, system model.

The Mac was busy with other builds and simulators the whole time, which slows the model. Treat these runs as proof that the measuring works, not as a speed for this Mac.

### Suite, 3 passes

[ios-simulator-2026-12-31-suite.csv](ios-simulator-2026-12-31-suite.csv), 12:47–12:59, load average 333 at the start and 980 at the end.

| Prompt | Samples | Time to first text (median, range) | Output tokens | Tokens/s (median, range) | Peak app memory |
|---|---|---|---|---|---|
| short-summary | 3 | 8350 ms (7562–10540) | 11 | not measured | 34 MB |
| medium-summary | 3 | 7870 ms (7841–20497) | 13 | not measured | 34 MB |
| question | 3 | 7480 ms (3775–35663) | 17 | not measured | 34 MB |
| long-answer | 3 | 26683 ms (25267–31863) | 262 | 1.7 (1.1–1.9) | 34 MB |

### Sustained, 5 minutes

[ios-simulator-2026-12-31-sustained.csv](ios-simulator-2026-12-31-sustained.csv), 13:15–13:21, load average 49 at the start and 235 at the end.

| Prompt | Samples | Time to first text (median, range) | Output tokens | Tokens/s (median, range) | Peak app memory |
|---|---|---|---|---|---|
| short-summary | 4 | 7802 ms (3965–8797) | 11 | not measured | 34 MB |
| medium-summary | 4 | 8156 ms (7954–11141) | 13 | not measured | 34 MB |
| question | 4 | 7654 ms (7495–7734) | 17 | not measured | 34 MB |
| long-answer | 4 | 17031 ms (11324–20379) | 262 | 6.1 (3.7–8.3) | 34 MB |

`long-answer` ran at 6.4, 8.3, 3.7 and 5.7 tokens/s, in that order. The Mac's load changed during the run and its heat was not measured, so this says nothing about slowdown from heat. An earlier sustained run at 12:59 is not saved: with the load near 1,000 it got through four prompts, only one of them long enough to time.

### Signposts beside the Foundation Models instrument

[ios-simulator-2026-12-31-trace.csv](ios-simulator-2026-12-31-trace.csv) is taken from a 60-second Instruments recording of the suite. Each `Benchmark` signpost lines up with one Foundation Models request, 4–7 ms apart at the start. Instruments counted the same tokens as the suite's CSV: 41 in and 11 out, 310 and 13, 63 and 17.

The other signposts were checked with `log stream` while the tests ran with the scripted model. Every begin had an end: `Ask` 18, `AskSpotlight` 1, `Enrichment` 119, `EnrichmentPart` 66, `SummaryStream` 12, `Benchmark` 47.

### Commands

```bash
# <sim> is the simulator's id. ONLY_ACTIVE_ARCH is needed: SpotlightSearchTool has no Intel simulator build.
xcodebuild build -project app/Cairn.xcodeproj -scheme Cairn -configuration Release \
  -destination "id=<sim>" -derivedDataPath build/dd-release ONLY_ACTIVE_ARCH=YES
xcrun simctl install <sim> build/dd-release/Build/Products/Release-iphonesimulator/Cairn.app
xcrun simctl launch --console --terminate-running-process <sim> dev.anhvule.Cairn -cairn-benchmark suite > suite.csv
xcrun simctl launch --console --terminate-running-process <sim> dev.anhvule.Cairn -cairn-benchmark sustained > sustained.csv
# simctl adds a "dev.anhvule.Cairn: <pid>" line to the output; delete it.

# The trace stores prompts in the clear. The benchmark only sends its own fixed ones.
xcrun xctrace record --no-prompt --device <sim> --template "Foundation Models" --instrument os_signpost \
  --time-limit 60s --output suite.trace --launch -- dev.anhvule.Cairn -cairn-benchmark suite

xcrun simctl spawn <sim> log stream --signpost --style compact --predicate 'subsystem == "dev.cairn"'
```

## Still to run on the iPhone 15 Pro Max

These have not been tried. Unlock the phone, and unplug it before the sustained run if it is paired over Wi-Fi: on a cable it charges, and the battery change means nothing.

```bash
xcodebuild build -project app/Cairn.xcodeproj -scheme Cairn -configuration Release \
  -destination "id=<udid>" -derivedDataPath build/dd-phone DEVELOPMENT_TEAM=<team> -allowProvisioningUpdates
xcrun devicectl device install app --device <udid> build/dd-phone/Build/Products/Release-iphoneos/Cairn.app
xcrun devicectl device process launch --console --terminate-existing --device <udid> \
  dev.anhvule.Cairn -cairn-benchmark suite > iphone-15-pro-max-suite.csv
xcrun devicectl device process launch --console --terminate-existing --device <udid> \
  dev.anhvule.Cairn -cairn-benchmark sustained > iphone-15-pro-max-sustained.csv
xcrun xctrace record --no-prompt --device <udid> --template "Foundation Models" --instrument os_signpost \
  --time-limit 60s --output suite.trace --launch -- dev.anhvule.Cairn -cairn-benchmark suite
```

Delete any lines `devicectl` adds around the CSV. The app can also run both from its Benchmark screen and export the file from there.
