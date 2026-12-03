# Status

- **Current milestone:** M7 (Foundation helpers and performance) — DONE
- **Last done:** M7 Foundation helpers: `Value(data:)` (strict, JSONError with offsets), `Value(json:)` and `Value(encodable:)` (JSONSerialization bridge, pre-validates with `isValidJSONObject` to avoid the ObjC exception on unsupported types like `NSDate`, throws `FoundationError(.unsupportedType)`), and `query.single(_:in:)` (Decodable, throws `FoundationError(.resultCount)` on 0 or >1 nodes). Benchmark product `jsonpath-benchmark` (10 queries incl. a descendant and a `match` filter, 10,000 runs each over a ~1 MiB doc) with results in `docs/PERF.md`; `scripts/check.sh` now runs it in full mode and has a `quick` mode. 11 new Foundation tests. Local check green (161 tests).
- **Next step:** M8 (final milestone) — README API guide verified against the real API, `CHANGELOG.md`, tag `v0.1.0`.
- **Blocked on:** nothing.

## Notes

- The compliance suite passes all 738 cases; the expected-failure list is empty.
- Parser split across QueryParser.swift (+Filter, +Function) to keep each file under 400 lines.
- Fixed two parser bugs found while reconciling tests with the CTS: slice starts now validated against the I-JSON range, and filter-query references preserve descendant segments so `@..a` is rejected as non-singular.
- The CTS `result` field is a flat list of expected values (each element may itself be an array); `results` holds alternative lists. The harness reads `result` as `[Any]` and wraps it as one alternative.
- The harness converts expected values by re-serializing to JSON and parsing with the library's own strict reader (no CoreFoundation), so it builds on Linux. Number equality is value-based (1 == 1.0), so JSONSerialization collapsing 1.0 to 1 is harmless.

## Needs the Maintainer

- Nothing yet.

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
