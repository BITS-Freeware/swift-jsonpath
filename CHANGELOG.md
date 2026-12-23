# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-23

### Security

- Documents nested deeper than 512 levels (`JSONReader`, `JSONValue(data:)`) and
  queries nested deeper than 256 levels (`JSONPathQuery.init`) now throw
  `JSONError.Kind.nestingTooDeep` / `JSONPathError.nestingTooDeep` instead of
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

- **Public types have new names**, because `Comparable` hid the standard
  library's and `Selector` and `Query` clashed with Apple's. Use
  `JSONPathQuery` for `Query`, `JSONValue` for `Value`, `JSONNumber` for
  `Number`, `JSONPathNode` for `ResultNode`, `JSONPathError` for
  `QueryError`, and `JSONBridgingError` for `FoundationError`. The parts of
  a query are inside `JSONPathQuery`, such as `JSONPathQuery.Selector`. The
  old names still work, with a warning, except `Query`, `Selector`, and
  `Comparable`.
- I-Regexp patterns are validated against the full RFC 9485 grammar.
  Patterns using `\d`, `\w`, lookaround, backreferences, lazy or possessive
  quantifiers, inline flags, `\Q..\E` or other non-I-Regexp syntax are now
  invalid, so `match`/`search` return false for them (RFC 9535 section
  2.4.3). `{n,}` is valid, as RFC 9485 allows. `^` and `$` still act as
  anchors.
- Strings and member names compare by Unicode scalars, without
  normalization (RFC 9535): `"\u00e9"` and `"e\u0301"` are no longer equal
  in filters, name selectors, `JSONValue ==` or `NormalizedPath ==`, and the
  reader no longer rejects an object with both as duplicate names.
- Queries are parsed as Unicode scalars: string literals starting with a
  combining mark, escapes followed by one, and CRLF whitespace are
  accepted. `JSONPathError` positions are scalar offsets.
- `NormalizedPath(string:)` accepts only normalized paths, of which a location
  has one: no other quotes, needless escapes, signs, or leading zeros.
- `JSONPathError` has a new case, `nestingTooDeep(position:)`, and `JSONError.Kind`
  has `nestingTooDeep`; exhaustive `switch` statements over them need a case.
- The `jsonpath-benchmark` product is gone. The `Benchmark` target remains:
  run it with `swift run -c release Benchmark`.
- Digits in numbers and member names must be ASCII (`isNumber` also accepted
  other scripts).
- `JSONPathQuery`, the types inside it, and `JSONPathNode` are `Sendable`.

### Fixed

- `JSONValue(json:)` and `JSONValue(encodable:)` read a `Double` back as itself on
  Apple platforms, where Foundation writes `1.1` as `1.1000000000000001`.
- A slice can be followed by another selector: `$[1:3, 0]` was refused.
- `$[-10::-1]` selects nothing when the array has fewer than 10 elements. It
  selected the first one.
- `length()` of an object is its number of members. It was Nothing.
- Function expressions are checked on both sides of a comparison and inside
  other functions, and by the types of RFC 9535 2.4.3: `$[?1 == count(1)]`,
  `$[?match(@.*, 'a')]`, and `$[?count(count(@.*)) == 1]` are errors, and
  `$[?match(@.a, null)]` is not. The error is a `JSONPathError`; it used to be of
  a type that is not public.
- `$[?!@.a == 1]` and array or object literals in a filter are errors, as the
  grammar has neither.
- Numbers keep every digit. An integer beyond 2^53 was rounded, so that
  `$[?@.id == 9007199254740993]` could not be written, two identifiers that
  differ in the last digits were equal, and `single` failed to decode them.
- The reader refuses a lone low surrogate escape (`"\udc00"`), as documented.
- `JSONValue(json:)` sorts members by key, as documented.
- Canonically equivalent patterns (for example a precomposed and a
  decomposed `é`) no longer share one cached compiled program.
- README now states Swift 5.10 or later, and the documentation describes the
  reader's I-JSON rules (duplicate names and lone surrogates are rejected).

### Performance

- Reading a document is 3 to 4 times as fast, and `$..name` twice.
- Comparing two large objects takes linear time, and a query that starts at
  `$` inside a filter runs once instead of once for each node.

### Added

- `JSONPathError.invalidFunction(position:reason:)`. An exhaustive `switch` needs
  a case for it.
- `JSONNumber.text`; `NormalizedPath` and `JSONPathNode` are `Hashable`, and
  `JSONPathQuery`, `JSONNumber`, and `NormalizedPath` have a `description`.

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
