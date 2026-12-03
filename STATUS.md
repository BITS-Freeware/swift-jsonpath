# Status

- **Current milestone:** M4 (Filters)
- **Last done:** M3 (Name, wildcard, index and slice evaluation) pushed (cf9aec5): evaluator for child/descendant segments with name, wildcard, index and slice selectors (normative slice algorithm incl. negative step and step 0; descendant in document order). Fixed the conformance harness to read the flat `result` field. Every non-filter suite case passes; expected-failures pruned to 323 filter/function cases. Local check green (87 unit + 5 conformance tests).
- **Next step:** check CI on 2dd7a91 (Linux portability fix); then M4 (filter selectors: existence tests, comparisons under 2.3.5.2.2 rules, logical && || ! with precedence/parens, relative @ and absolute $ queries, singular-query checks).
- **Blocked on:** nothing.

## Notes

- Expected-failures list is now 323 names, all filter or function-extension cases (M4/M5 work). Every non-filter suite case passes.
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
