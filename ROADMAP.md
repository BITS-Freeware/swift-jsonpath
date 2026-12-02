# Roadmap

Goal: `swift-jsonpath` 0.1.0, a dependency-free Swift library (5.10+, macOS 13+, iOS 16+, Linux) that implements JSONPath exactly as RFC 9535 defines it: the full query grammar, every selector and segment, filter expressions with the comparison and logical rules, the five standard function extensions with their type checks, and normalized paths for every result.

Fixed choices: Swift Package Manager only; one library product, `JSONPath`; no dependencies outside the Swift standard library and Foundation; MIT license; `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories). The library brings its own small JSON value type (`JSONPath.Value`: null, bool, number, string, array, object with member order kept) and its own JSON reader, so results do not depend on `JSONSerialization`'s number or ordering behavior. Integers are exact within the I-JSON range (RFC 7493, -(2^53)+1 to 2^53-1).

Oracles:
- The JSONPath Compliance Test Suite (github.com/jsonpath-standard/jsonpath-compliance-test-suite: `cts.json`, built from its `tests/` folder), vendored under `Tests/Conformance/jsonpath-compliance-test-suite/` with a `SOURCE.md` naming the upstream commit and license. Each case has a `selector` and either `invalid_selector: true` or a `document` with `result` (one ordered list of values) or `results` (several acceptable lists, where order is not fixed); later versions also give `result_paths` or `results_paths`, and when present the normalized paths must match too.
- Every example in RFC 9535 (the tables in sections 1.5, 2.3 and 2.4, and the examples in 2.5, 2.6 and 2.7), written into tests with the section number in each test name.

## M0: Skeleton and CI
Package `JSONPath`, `scripts/check.sh` (swift build, swift test), `.github/workflows/ci.yml` on `ubuntu-latest` and `macos-latest`, and the vendored suite with its `SOURCE.md`. A test harness that loads `cts.json` and runs every case, with the cases expected to fail for now listed in one file by name (not skipped silently). Each later milestone shrinks that list.
Done when: `scripts/check.sh` passes locally and on CI.

## M1: JSON values
`JSONPath.Value` and a strict JSON reader (RFC 8259) over `String` and `Data`: member order kept, duplicate member names rejected, numbers kept exactly (integers as `Int64` when they fit the I-JSON range, otherwise `Double`), and errors with line, column and byte offset. Equality follows RFC 9535 section 2.3.5.2.2 (numbers compare by value, so `1` equals `1.0`).
Done when: unit tests cover every JSON value kind, every reader error, and number equality across forms; every suite `document` parses.

## M2: Parser
Parse a query into an abstract syntax tree: the root `$`, child segments (`.name`, `.*`, `[...]`) and descendant segments (`..name`, `..*`, `..[...]`), and the selectors name (single or double quoted, with every escape in section 2.3.1.1), wildcard, index (with the I-JSON range and no leading zeros or `-0`), slice (`start:end:step`, each optional), and filter (`?<expr>`). No whitespace where the grammar forbids it. Errors carry the character position.
Done when: every suite case with `invalid_selector: true` that is about syntax fails to parse, every valid selector parses, and unit tests cover each grammar rule in section 2.

## M3: Name, wildcard, index and slice
Evaluate child and descendant segments with name, wildcard, index (negative indexes count from the end) and slice selectors, using the normative slice algorithm in section 2.3.4.2.2 (including negative step and step 0). Descendant segments visit nodes in document order as section 2.5.2.2 describes.
Done when: every suite case without a filter passes.

## M4: Filters
Filter selectors: existence tests (`@.a`), comparisons (`== != < <= > >=`) under section 2.3.5.2.2's rules (comparisons with `Nothing`, mixed types, and arrays or objects only by `==` and `!=`), logical `&& || !` with precedence and parentheses, relative `@` and absolute `$` queries inside filters, and singular-query checks (a comparison operand must be a singular query).
Done when: every suite case with a filter and no function call passes.

## M5: Function extensions
The type system of section 2.4.1 (ValueType, LogicalType, NodesType) checked at parse time, and the five functions: `length`, `count`, `match`, `search` and `value`. `match` and `search` use I-Regexp (RFC 9485): check the pattern against the I-Regexp grammar, then translate it to `NSRegularExpression` (dot matches any character but CR and LF, `match` anchored at both ends). An invalid regexp makes the function result `LogicalFalse`, not an error. A registry lets callers add their own functions with declared types.
Done when: every suite case passes (the expected-to-fail list is empty), and unit tests cover each type-check error and each I-Regexp construct.

## M6: Normalized paths
Every result node carries its normalized path (section 2.7: `$['a'][0]` form, with the exact escaping rules). `query.nodes(in:)` returns `(path, value)` pairs; `query.values(in:)` returns values only. A parser for normalized paths turns one back into a location.
Done when: every suite case that gives `result_paths` or `results_paths` matches them, and for 1,000 seeded random documents and queries, looking up each result's normalized path gives back the same value.

## M7: Foundation helpers and performance
Build `JSONPath.Value` from `Data`, from `JSONSerialization` objects, and from `Encodable` types; a `Decodable` helper for single results. A benchmark (run 10 typical queries, including one descendant query and one filter with `match`, 10,000 times each over a 1 MB document; record the times in `docs/PERF.md`) and a quick mode in `scripts/check.sh`.
Done when: tests cover the helpers and the benchmark runs in `scripts/check.sh`.

## M8: Documentation and 0.1.0
README API guide with examples verified against the real API, `CHANGELOG.md`, and tag `v0.1.0`.
Done when: the tag is pushed with CI green. Then list "Move to BITS-Freeware" under Needs the Maintainer.
