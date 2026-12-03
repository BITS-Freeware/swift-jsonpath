# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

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
