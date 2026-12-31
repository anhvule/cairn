#!/bin/sh
# Builds Cairn's tests with a patched copy of MLX that can start on a simulator, CPU only.
# For checking the MLX code without an iPhone. The app itself never uses this copy.
#
#   playground/mlx-simulator-cpu/build.sh <simulator id> [extra xcodebuild settings]
set -eu
cd "$(dirname "$0")/../.."
SIM="$1"; shift
PACKAGES="$PWD/build/mlx-cpu-packages"
ALLOCATOR="$PACKAGES/checkouts/mlx-swift/Source/Cmlx/mlx/mlx/backend/metal/allocator.cpp"

xcodebuild -resolvePackageDependencies -project app/Cairn.xcodeproj -scheme Cairn \
  -clonedSourcePackagesDirPath "$PACKAGES" >/dev/null
# The simulator's GPU refuses the shared-memory heap MLX makes at startup. MLX already
# works without one: small buffers are then allocated one by one.
if ! grep -q TARGET_OS_SIMULATOR "$ALLOCATOR"; then
  chmod u+w "$ALLOCATOR"
  perl -0pi -e '
    s/^/#include <TargetConditionals.h>\n/;
    s/(  auto heap_desc = .*?residency_sets_\.insert\(heap_\.get\(\)\);\n)/#if !TARGET_OS_SIMULATOR\n$1#endif\n/s
  ' "$ALLOCATOR"
fi
grep -q '^#if !TARGET_OS_SIMULATOR' "$ALLOCATOR"

# Release, because MLX without optimisation is far too slow on a CPU.
xcodebuild build-for-testing -project app/Cairn.xcodeproj -scheme Cairn -configuration Release \
  -destination "id=$SIM" -clonedSourcePackagesDirPath "$PACKAGES" -derivedDataPath build/dd-mlx-cpu \
  -skipPackageUpdates -jobs 4 ONLY_ACTIVE_ARCH=YES ENABLE_TESTABILITY=YES "$@"
