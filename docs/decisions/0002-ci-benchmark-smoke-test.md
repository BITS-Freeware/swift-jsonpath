# 0002 — CI benchmark runs a smoke test, not the full measurement

## Context

`scripts/check.sh` (full mode) runs `swift run -c release jsonpath-benchmark`,
and CI runs `scripts/check.sh`. The benchmark's default is the full
10,000-iteration measurement over a ~1 MB document. On the `macos-latest`
runner that took ~13 minutes and was then `Killed: 9` (SIGKILL, exit 137) —
the workload is too heavy for a CI job. The full measurement is a performance
number (recorded in `docs/PERF.md`), not a correctness check.

## Decision

The benchmark accepts an optional iteration-count argument
(`jsonpath-benchmark [N]`), defaulting to 10,000. `check.sh` full mode runs
`jsonpath-benchmark 100` — a fast smoke test that exercises every query path
and the benchmark binary itself. The full 10,000-iteration measurement is
produced by running the binary with no argument, and its results are what
`docs/PERF.md` records.

## Consequences

- CI stays fast and green; the benchmark still runs in CI (satisfying the M7
  done-criterion) as a smoke test.
- `docs/PERF.md` numbers come from a direct full run, not from CI.
- The default (no argument) is unchanged, so the documented 10,000-iteration
  measurement is preserved.
