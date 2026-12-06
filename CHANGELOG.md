# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Security

- Documents nested deeper than 512 levels (`JSONReader`, `Value(data:)`) and
  queries nested deeper than 256 levels (`Query.init`) now throw
  `JSONError.Kind.nestingTooDeep` / `QueryError.nestingTooDeep` instead of
  overflowing the stack. Both limits are configurable.
- `match` and `search` run on a non-backtracking matcher with cached
  compiled patterns, so patterns such as `(a+)+$` can no longer hang.
  Large character classes and counted repetitions no longer multiply the
  per-character cost.
- Compiling a pattern that repeats an empty group, such as
  `((((){1000}){1000}){1000}){1000}`, no longer hangs: a repeated node that
  emits nothing is compiled once, and compilation has a step budget.
- A long flat chain of `||` or `&&` operands (100,000) no longer overflows
  the stack during evaluation, and long segment lists over wide documents
  no longer cost segments x nodes.
- `NormalizedPath(string:)` runs in linear time (a 40,000-step path took
  about a minute).

### Changed

- I-Regexp patterns are validated against the full RFC 9485 grammar.
  Patterns using `\d`, `\w`, lookaround, backreferences, lazy or possessive
  quantifiers, inline flags, `\Q..\E` or other non-I-Regexp syntax are now
  invalid, so `match`/`search` return false for them (RFC 9535 section
  2.4.3). `{n,}` is valid, as RFC 9485 allows. `^` and `$` still act as
  anchors.
- Strings and member names compare by Unicode scalars, without
  normalization (RFC 9535): `"\u00e9"` and `"e\u0301"` are no longer equal
  in filters, name selectors, `Value ==` or `NormalizedPath ==`, and the
  reader no longer rejects an object with both as duplicate names.
- Queries are parsed as Unicode scalars: string literals starting with a
  combining mark, escapes followed by one, and CRLF whitespace are
  accepted. `QueryError` positions are scalar offsets.
- `NormalizedPath(string:)` rejects indices with a sign or leading zeros.
- `QueryError` has a new case, `nestingTooDeep(position:)`, and `JSONError.Kind`
  has `nestingTooDeep`; exhaustive `switch` statements over them need a case.
- The `jsonpath-benchmark` product is gone. The `Benchmark` target remains:
  run it with `swift run -c release Benchmark`.
- Digits in numbers and member names must be ASCII (`isNumber` also accepted
  other scripts).
- The AST types (`Query`, `Segment`, `Selector`, `FilterExpr`, `Literal`, and
  related types) and `ResultNode` are `Sendable`.

### Fixed

- Canonically equivalent patterns (for example a precomposed and a
  decomposed `é`) no longer share one cached compiled program.
- README now states Swift 5.10 or later, and the documentation describes the
  reader's I-JSON rules (duplicate names and lone surrogates are rejected).

## [0.1.0] - 2026-12-03

First release.

### Added

- `Value`: a dependency-free JSON value type with a strict, spec-conformant
  reader (`Value(data:)`) that reports line, column and byte offset on bad
  input, and a writer (`JSONSerializer`).
- `Query`: parse a JSONPath (RFC 9535) source once, then evaluate it against
  any `Value`. Supports the full grammar including recursive descent, slices,
  filters and the standard function extensions (`length`, `count`, `match`,
  `search`, `value`).
- I-Regexp (RFC 9485) for the `match` and `search` functions.
- `NormalizedPath`: normalized path form, parseable from its string form and
  usable to look a value up in a document.
- `ResultNode` / `Query.nodes` / `Query.values`: result nodes carrying the
  matched value and its normalized path.
- Foundation bridges: `Value(json:)` and `Value(encodable:)` (from
  `JSONSerialization` objects and `Encodable` types), and a `Decodable`
  single-result helper `Query.single(_:in:)`.
- `jsonpath-benchmark` executable and `docs/PERF.md` reference numbers.
- Conformance test harness against the public JSONPath Compliance Test Suite.
