#!/bin/bash
# run.sh <booted simulator name> [real]
# Walks through capture, search and Ask on made-up notes, logging every network
# call the app makes. Build first: xcodebuild build-for-testing (see README.md).
# "real" asks Apple's model instead of the scripted one.
set -eu
cd "$(dirname "$0")/../.."
here=playground/network-watch; out=$PWD/build/netwatch; mode=${2:-scripted}; mkdir -p "$out"
sim=$(xcrun simctl list devices booted | sed -n "s/^ *$1 (\([-0-9A-F]*\)).*/\1/p" | head -1)
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path); target=arm64-apple-ios27.0-simulator
xcrun --sdk iphonesimulator clang -target $target -isysroot "$sdk" -dynamiclib -framework Network \
  -o "$out/netlog.dylib" $here/netlog.c
xcrun --sdk iphonesimulator swiftc -parse-as-library -target $target -sdk "$sdk" -o "$out/control" $here/control.swift

rm -f "$out/control.log" "$out/$mode.log" "$out/$mode-system.txt"
SIMCTL_CHILD_NETLOG=$out/control.log SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=$out/netlog.dylib \
  xcrun simctl spawn "$sim" "$out/control"
calls=$(grep -vc '^loaded' "$out/control.log" || true)
echo "control: $calls network calls logged"
[ "$calls" -gt 0 ] || { echo "the control logged nothing, so a run would prove nothing" >&2; exit 1; }

# The simulator's own system processes, seen from outside: names only, twice a second.
boot=$(pgrep -f "launchd_sim .*$sim" | head -1)
while :; do
  lsof -nP -a -i -p "$(pgrep -P "$boot" | paste -sd, -)" 2>/dev/null | awk 'NR>1 && /->/ {print $1}' || true
  sleep 0.5
done >> "$out/$mode-system.txt" &
watcher=$!; trap 'kill $watcher' EXIT

[ "$mode" = real ] && export TEST_RUNNER_CAIRN_REAL_MODEL=1
export TEST_RUNNER_CAIRN_NETLOG=$out/$mode.log TEST_RUNNER_CAIRN_NETLOG_LIBRARY=$out/netlog.dylib
export TEST_RUNNER_CAIRN_VOICE_NOTE=$PWD/app/CairnCore/Tests/CairnCoreTests/Device/voice-note.m4a
xcodebuild test-without-building -project app/Cairn.xcodeproj -scheme Cairn \
  -destination "platform=iOS Simulator,id=$sim" -derivedDataPath build/dd -parallel-testing-enabled NO \
  -only-testing:CairnUITests/CaptureSearchAskTests > "$out/$mode-test.log" 2>&1 || true
grep -aE "error:|Test Case.*(passed|failed)|WALK" "$out/$mode-test.log" | cut -c1-400
date "+%Y-%m-%d %H:%M"
echo "Cairn, $mode model: $(grep -c '^loaded in Cairn' "$out/$mode.log") launch, $(grep -vc '^loaded' "$out/$mode.log") network calls"
grep -v '^loaded' "$out/$mode.log" || true
echo "system processes with a connection open meanwhile:"; sort "$out/$mode-system.txt" | uniq -c
