# Status

- **Current milestone:** M5 (Function extensions) — DONE
- **Last done:** M5 runtime evaluation: the five functions length/count/match/search/value are evaluated at runtime. match/search use the I-Regexp (RFC 9485) translator (dot = any but CR/LF, anchored with absolute anchors, invalid pattern → LogicalFalse). All 738 compliance cases pass; the expected-failure list is empty. 15 new I-Regexp unit tests. Local check green (149 + 6 tests).
- **Next step:** M6 (normalized paths) — read the M6 section of ROADMAP.md and implement it.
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
