#!/bin/sh
# Runs exactly what CI runs. Must pass before every push.
#
# Usage:
#   scripts/check.sh        full check: build, test, benchmark
#   scripts/check.sh quick  quick check: build and test only (no benchmark)
set -eu

cd "$(dirname "$0")/.."

mode="${1:-full}"

swift build
swift test

if [ "$mode" = "full" ]; then
    # The full 10,000-iteration measurement is too slow for CI, so the check
    # runs a fast smoke test (100 iterations). Run the binary directly with no
    # argument for the full measurement recorded in docs/PERF.md.
    swift run -c release jsonpath-benchmark 100
fi
