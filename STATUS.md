# Status

- **Current milestone:** M3 (Name, wildcard, index and slice evaluation)
- **Last done:** M2 (Parser) pushed (09dfcfa): recursive-descent parser builds the query AST (root, child/descendant segments, name/wildcard/index/slice/filter selectors); errors carry the character position. Local check green (87 unit + 5 conformance tests).
- **Next step:** check CI on 09dfcfa; then M3 (evaluate child/descendant segments with name/wildcard/index/slice, normative slice algorithm incl. negative step and step 0; descendant in document order).
- **Blocked on:** nothing.

## Notes

- Expected-failures list is now 498 names (475 valid + 23 function-extension invalid cases). The 23 are M4/M5 work (function arity/semantics), not syntax.
- Parser split across QueryParser.swift (+Filter, +Function) to keep each file under 400 lines.
- Fixed two parser bugs found while reconciling tests with the CTS: slice starts now validated against the I-JSON range, and filter-query references preserve descendant segments so `@..a` is rejected as non-singular.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-02: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-02: M0 skeleton: Package.swift, Query stub, conformance harness + expected-failures list, CI, check.sh. Local check green.
- 2026-12-02: M0 pushed (88fa197); CI green.
- 2026-12-02: M1: Value + strict JSON reader, unit tests, all 475 suite documents parse. Local check green (32 tests).
- 2026-12-02: M1 pushed (1015eb6); CI green.
- 2026-12-02: M2 parser: AST, recursive-descent parser (3 files), parser unit tests, expected-failures pruned to 498. Local check green (87 + 5 tests).
