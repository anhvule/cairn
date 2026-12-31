#!/bin/sh
# Compare Core AI with Natural Language without an iPhone (decision 0017).
# The simulator can run neither model, so both embed the texts on this Mac and
# Cairn's own search ranks them in the simulator.
#
#     ./compare_embedders.sh <simulator id>
set -eu
cd "$(dirname "$0")"
OUT="$PWD/out/compare"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodebuild build-for-testing -quiet -project ../app/Cairn.xcodeproj -scheme CairnEvals \
  -destination "platform=iOS Simulator,id=$1" -derivedDataPath ../build/dd-evals -jobs 4 \
  SWIFT_OPTIMIZATION_LEVEL=-O
evals() {
  TEST_RUNNER_CAIRN_EVALS=1 TEST_RUNNER_CAIRN_EMBEDDINGS="$OUT" \
    xcodebuild test-without-building -project ../app/Cairn.xcodeproj -scheme CairnEvals \
    -destination "platform=iOS Simulator,id=$1" -derivedDataPath ../build/dd-evals \
    -only-testing:CairnEvals/EmbedderComparisonTests"$2" > "$OUT/test.log" 2>&1 ||
    { tail -40 "$OUT/test.log"; exit 1; }
}

evals "$1" "/writeTexts()"
echo "# $(date +%F). Vectors and embedding speed: Mac $(sysctl -n hw.model), $(sysctl -n machdep.cpu.brand_string), macOS $(sw_vers -productVersion)."
echo "# Load average at the start:$(uptime | sed 's/.*averages*://')"
xcrun swiftc -O -parse-as-library embed_texts.swift \
  ../app/CairnCore/Sources/CairnCore/Embedder.swift -o "$OUT/embed_texts"
"$OUT/embed_texts" "$OUT"
uv run --group embedder python embed_texts.py "$OUT" 2> "$OUT/python.log" || { cat "$OUT/python.log"; exit 1; }
echo "# Ranking and search speed: iPhone simulator $1 on that Mac, Debug build with -O."
evals "$1" ""
grep -o 'EVAL .*' "$OUT/test.log"
