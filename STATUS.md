# Status

- **Current milestone:** M8 (final milestone) — DONE. swift-jsonpath is complete.
- **Last done:** M8: README API guide (every example verified by compiling and running against the real API), `CHANGELOG.md`, tag `v0.1.0`. Also fixed the CI benchmark: the full 10,000-iteration measurement was too slow for CI (killed on the macos runner), so the benchmark now takes an optional iteration count (default 10,000) and `check.sh` full mode runs a 100-iteration smoke test (docs/decisions/0002).
- **Next step:** none — all milestones done.
- **Blocked on:** nothing.

## Notes

- The compliance suite passes all 738 cases; the expected-failure list is empty.
- Parser split across QueryParser.swift (+Filter, +Function) to keep each file under 400 lines.
- Fixed two parser bugs found while reconciling tests with the CTS: slice starts now validated against the I-JSON range, and filter-query references preserve descendant segments so `@..a` is rejected as non-singular.
- The CTS `result` field is a flat list of expected values (each element may itself be an array); `results` holds alternative lists. The harness reads `result` as `[Any]` and wraps it as one alternative.
- The harness converts expected values by re-serializing to JSON and parsing with the library's own strict reader (no CoreFoundation), so it builds on Linux. Number equality is value-based (1 == 1.0), so JSONSerialization collapsing 1.0 to 1 is harmless.

## Needs the Maintainer

- Add the upstream BSD-2-Clause license text (with its copyright line) next to `Tests/Conformance/jsonpath-compliance-test-suite/cts.json`; a NOTICE names the project for now.
- Decide on `^` and `$` in `match`/`search`: RFC 9485's grammar makes them literal characters, but the vendored compliance suite expects anchoring, so they are accepted as anchors (docs/decisions/0003).
- Breaking API changes left for a decision: rename generic public types (`Value`, `Number`, `Query`, `Segment`, `Selector`, `Literal`, `JSONError`), unify `QueryError`/`JSONError`/`FoundationError`, share one JSON package across the sibling libraries, and enable Swift 6 language mode.
- Decide whether to lower the I-Regexp program cap (10,000 instructions; worst case about 4 s per 100,000-character string) or add a lazy DFA.
- Decide whether the reader should offer an option to accept duplicate member names and lone surrogates (currently rejected, documented as I-JSON rules).

## Log

- 2026-12-02: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-02: M0 skeleton: Package.swift, Query stub, conformance harness + expected-failures list, CI, check.sh. Local check green.
- 2026-12-02: M0 pushed (88fa197); CI green.
- 2026-12-02: M1: Value + strict JSON reader, unit tests, all 475 suite documents parse. Local check green (32 tests).
- 2026-12-02: M1 pushed (1015eb6); CI green.
- 2026-12-02: M2 parser: AST, recursive-descent parser (3 files), parser unit tests, expected-failures pruned to 498. Local check green (87 + 5 tests).
- 2026-12-02: M2 pushed (09dfcfa); CI green.
- 2026-12-02: M3 evaluator: name/wildcard/index/slice for child+descendant segments, normative slice algorithm; harness reads flat `result`; expected-failures pruned to 323 (all filter/function). Local check green (87 + 5 tests).
- 2026-12-03: M4 filters: existence, comparisons (2.3.5.2.2), logical && || ! with precedence/parens, @ and $ queries, singular checks. Every pure-filter case passes; expected-failures pruned to 115 (all function). Local check green.
- 2026-12-03: M5 parse-time well-typedness: FunctionWellTypedness.swift (signature table + validators), wired into test-expr and comparison contexts. 23 invalid function selectors rejected; expected-failures pruned 115→92. 12 new unit tests. Local check green (134 tests).
- 2026-12-03: M5 runtime evaluation: IRegexp.swift (I-Regexp validator + NSRegularExpression translator, absolute anchors), evalFunction/evalFunctionArg in Evaluator+Filter.swift. All 738 compliance cases pass; expected-failure list emptied. 15 I-Regexp unit tests. Local check green (149 + 6 tests). M5 done.
- 2026-12-03: M6 normalized paths: NormalizedPath.swift (parse + render, RFC 9535 §2.3.4.3 escaping — only `'`, `\`, control chars escaped; `"` literal). Evaluator returns each node's path; harness asserts `result_paths`/`results_paths`. 1,000-seed round-trip test (1,191 nodes). All 738 cases pass with path assertions live. Local check green (150 + 6 tests). M6 done.
- 2026-12-03: M7 Foundation helpers + benchmark: Foundation.swift (`Value(data:)` strict; `Value(json:)`/`Value(encodable:)` JSONSerialization bridge with `isValidJSONObject` pre-validation so unsupported types throw `FoundationError(.unsupportedType)` instead of raising an ObjC exception; `query.single(_:in:)` Decodable with `FoundationError(.resultCount)`). Benchmark product (10 queries, 10k runs, ~1 MiB doc) + `docs/PERF.md`; `check.sh` full mode runs it, `quick` mode skips it. 11 new tests. Local check green (161 tests). M7 done.
- 2026-12-03: M7 CI fix: the full 10,000-iteration benchmark was too slow for CI (killed on the macos runner), so the benchmark takes an optional iteration count (default 10,000) and `check.sh` full mode runs a 100-iteration smoke test (docs/decisions/0002). Pushed (42d6c2b); CI green (1m31s).
- 2026-12-03: M8: README API guide (every example verified by compiling and running against the real API), `CHANGELOG.md`, tag `v0.1.0` pushed at the green commit 42d6c2b. M8 done — swift-jsonpath is complete.
- 2026-12-03: moved to BITS-Freeware/swift-jsonpath.
- 2026-12-04: audit fixes: depth limits for reader (512) and query parser (256), RFC 9485 grammar validator with non-backtracking matcher and pattern cache, ASCII-only digits, Sendable AST, Benchmark no longer a product, Swift 5.10 CI job, hostile-input tests (docs/decisions/0003, 0004).
- 2026-12-04: verification pass: {n,} accepted, regex cache keyed by scalars, class and per-step cost reduced, strings compared by scalars (no normalization), queries parsed as scalars (combining marks, CRLF), balanced logical chains (stack overflow on long ||/&& chains), linear normalized-path parsing, 0.1.0 initializers kept; property, differential, fuzz and concurrency tests.
