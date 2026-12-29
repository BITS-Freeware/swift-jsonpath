# Status

- **Current milestone:** maintenance after 0.2.0 (all milestones are done).
- **Last done:** review against RFC 9535 and an independent implementation (2026-12-23).
- **Next step:** none open.
- **Blocked on:** nothing.

## Notes

- The compliance suite passes all 738 cases; the expected-failure list is empty.
- Parser split across QueryParser.swift (+Filter, +Function) to keep each file under 400 lines.
- Fixed two parser bugs found while reconciling tests with the CTS: slice starts now validated against the I-JSON range, and filter-query references preserve descendant segments so `@..a` is rejected as non-singular.
- The CTS `result` field is a flat list of expected values (each element may itself be an array); `results` holds alternative lists. The harness reads `result` as `[Any]` and wraps it as one alternative.
- The harness converts expected values with `JSONValue(json:)`, so it builds on Linux. Foundation on Apple platforms writes doubles with 17 digits, which that bridge undoes. Number equality is value-based (1 == 1.0), so JSONSerialization collapsing 1.0 to 1 is harmless.

## Needs the Maintainer

- Add the upstream BSD-2-Clause license text (with its copyright line) next to `Tests/Conformance/jsonpath-compliance-test-suite/cts.json`; a NOTICE names the project for now.
- Decide on `^` and `$` in `match`/`search`: RFC 9485's grammar makes them literal characters, but the vendored compliance suite expects anchoring, so they are accepted as anchors (docs/decisions/0003).
- Breaking API changes left for a decision: unify `JSONPathError`/`JSONError`/`JSONBridgingError`, share one JSON package across the sibling libraries, and enable Swift 6 language mode.
- Decide whether to lower the I-Regexp program cap (10,000 instructions; worst case about 4 s per 100,000-character string) or add a lazy DFA.
- Decide whether the reader should offer an option to accept duplicate member names and lone surrogates (currently rejected, documented as I-JSON rules).

## Log

Older entries are in `docs/LOG.md`.

- 2026-12-04: verification pass: {n,} accepted, regex cache keyed by scalars, class and per-step cost reduced, strings compared by scalars (no normalization), queries parsed as scalars (combining marks, CRLF), balanced logical chains (stack overflow on long ||/&& chains), linear normalized-path parsing, 0.1.0 initializers kept; property, differential, fuzz and concurrency tests.
- 2026-12-23: second review: slices in selections, backward slices, `length()` of objects, function types, exact numbers, a faster reader and evaluator, and CI with a pinned action.
- 2026-12-23: the Foundation bridges undo the 17-digit doubles of Apple platforms.
- 2026-12-23: public types renamed so that none clashes with the standard library or Apple's SDKs (decision 0005).
- 2026-12-23: version 0.2.0.
- 2026-12-24: releases come from a workflow once CI passes on `main`.
- 2026-12-25: the README lists the web pages to keep current with each release.
- 2026-12-29: the working guide says which cryptography may be added.
