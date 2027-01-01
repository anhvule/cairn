#!/bin/sh
# Compare Ask's two ways of finding notes in the simulator (decision 0013).
# The simulator has no sentence embeddings, so the vectors Cairn's index needs
# are made on this Mac. Both searches run in the simulator.
#
#     ./compare_spotlight.sh <simulator id>
set -eu
cd "$(dirname "$0")"
OUT="$PWD/out/spotlight"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodebuild build-for-testing -quiet -project ../app/Cairn.xcodeproj -scheme CairnEvals \
  -destination "platform=iOS Simulator,id=$1" -derivedDataPath ../build/dd-evals -jobs 4 \
  SWIFT_OPTIMIZATION_LEVEL=-O
evals() {
  TEST_RUNNER_CAIRN_EVALS=1 TEST_RUNNER_CAIRN_EMBEDDINGS="$OUT" \
    xcodebuild test-without-building -project ../app/Cairn.xcodeproj -scheme CairnEvals \
    -destination "platform=iOS Simulator,id=$1" -derivedDataPath ../build/dd-evals \
    -parallel-testing-enabled NO -only-testing:CairnEvals/"$2" > "$OUT/test.log" 2>&1 ||
    { grep -E '^EVAL|✘|error:' "$OUT/test.log"; exit 1; }
}

evals "$1" "EmbedderComparisonTests/writeTexts()"
xcrun swiftc -O -parse-as-library embed_texts.swift \
  ../app/CairnCore/Sources/CairnCore/Embedder.swift -o "$OUT/embed_texts"
"$OUT/embed_texts" "$OUT" > "$OUT/embed.log"
echo "# SIMULATOR, not an iPhone. $(date +%F), $(xcrun simctl getenv "$1" SIMULATOR_MODEL_IDENTIFIER) on iOS $(xcrun simctl getenv "$1" SIMULATOR_RUNTIME_VERSION), Debug build with -O."
echo "# Run on Mac $(sysctl -n hw.model), $(sysctl -n machdep.cpu.brand_string), macOS $(sw_vers -productVersion). Natural Language vectors made on that Mac."
echo "# Load average at the start:$(uptime | sed 's/.*averages*://')"
echo "# Command: python/compare_spotlight.sh <simulator id>"
grep embed-question "$OUT/embed.log"
evals "$1" SpotlightComparisonTests
echo "# Load average at the end:$(uptime | sed 's/.*averages*://')"
grep -o '^EVAL .*' "$OUT/test.log"
