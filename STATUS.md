# Status

- **Current milestone:** M5 (Function extensions)
- **Last done:** M4 (Filters) pushed (01c9f4c): filter selectors — existence tests, comparisons under 2.3.5.2.2 (Nothing, mixed types, arrays/objects only by ==/!=), logical && || ! with precedence/parens, relative @ and absolute $ queries, singular-query checks. Every pure-filter suite case passes; expected-failures pruned to 115 function-related cases. Local check green.
- **Next step:** M5 — the 2.4.1 type system (ValueType/LogicalType/NodesType) checked at parse time, and the five functions length/count/match/search/value. match and search use I-Regexp (RFC 9485): validate the pattern, translate to NSRegularExpression (dot = any but CR/LF; match anchored both ends); an invalid regexp yields LogicalFalse, not an error. A registry lets callers add functions with declared types.
- **Blocked on:** nothing.

## Notes

- Expected-failures list is now 115 names, all function-extension cases (M5 work). Every pure-filter and non-function suite case passes.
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
