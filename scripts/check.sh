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
    swift run -c release jsonpath-benchmark
fi
