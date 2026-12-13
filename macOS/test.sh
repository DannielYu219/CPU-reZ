#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/tests
ARCH=${TEST_ARCH:-$(uname -m)}
case "$ARCH" in arm64|x86_64) ;; *) exit 2 ;; esac
OUT="$PWD/build/tests/$ARCH"
mkdir -p "$OUT"
swift_test() {
    NAME=$1
    shift
    xcrun swiftc -swift-version 5 -target "$ARCH-apple-macos14.0" "$@" "macOS/Tests/$NAME.swift" -o "$OUT/$NAME"
    "$OUT/$NAME"
}
swift_test CoreTopologyTests macOS/Sources/Hardware.swift macOS/Sources/HardwareProfile.swift macOS/Sources/*Specifications.swift
swift_test PowerMetricsTests macOS/Sources/PowerMetrics.swift -framework ServiceManagement
xcrun clang -arch "$ARCH" -Wall -Wextra -Werror -ImacOS/Sources macOS/Tests/FrequencyLineTests.c -o "$OUT/FrequencyLineTests"
"$OUT/FrequencyLineTests"
if [ "$ARCH" = arm64 ]; then
    xcrun clang -arch arm64 -O3 -ffp-contract=off -ICPU-reZ macOS/Tests/neon_verify.c legacy-v1/cpuz_bench_neon.c -o "$OUT/neon_verify"
    "$OUT/neon_verify"
fi
xcrun clang -arch "$ARCH" -O3 -ffp-contract=off -Wall -Wextra -ICPU-reZ macOS/Sources/BenchDriver.c legacy-v1/cpuz_bench_neon.c -o "$OUT/rez_bench"
xcrun swiftc -swift-version 5 -target "$ARCH-apple-macos14.0" -import-objc-header macOS/Sources/References.h -I CPU-reZ \
    macOS/Sources/Benchmark.swift macOS/Tests/RunnerTests.swift -o "$OUT/RunnerTests"
"$OUT/RunnerTests" "$OUT/rez_bench"
