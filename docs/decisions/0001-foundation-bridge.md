# 0001 — Foundation bridge for `Value`

## Context

M7 requires building `JSONPath.Value` from `Data`, from
`JSONSerialization` objects, and from `Encodable` types, plus a
`Decodable` helper for single results. The natural bridge is
`JSONSerialization`, which already converts between `Any` and JSON.

Two problems surfaced while implementing it:

1. `JSONSerialization.data(withJSONObject:)` does not throw a Swift
   error for unsupported types such as `NSDate`; it raises an Objective-C
   exception (`NSInvalidArgumentException`), which Swift cannot catch.
2. `JSONSerialization.isValidJSONObject(_:)` only accepts top-level
   arrays and dictionaries, not bare scalars, so it cannot be used
   directly to validate a single value.

## Decision

`Value(json:)` and `Value(encodable:)` both funnel through one helper
that:

- wraps the value in a one-element array so `isValidJSONObject` accepts
  scalars as well as containers;
- calls `isValidJSONObject` first and throws
  `FoundationError(.unsupportedType)` if it is false, so unsupported
  types produce a catchable Swift error instead of an ObjC exception;
- serializes the wrapped array, parses it with `JSONReader`, and
  unwraps the single element.

`Value(data:)` parses the data directly with `JSONReader` (no
`JSONSerialization` round-trip), so it is the strict path and reports
`JSONError` with byte offsets.

The `Decodable` helper (`query.single(_:in:)`) decodes the single
selected node and throws `FoundationError(.resultCount)` when the query
selects zero or more than one node.

## Consequences

- Every supported `JSONSerialization` type (numbers, strings, booleans,
  `NSNull`, arrays, dictionaries) round-trips through the bridge, and
  unsupported types fail with a proper `FoundationError` rather than
  crashing the process.
- The bridge is intentionally a little slower than a direct conversion
  (it serializes then re-parses), but the cost is negligible compared
  with the cost of the JSONPath evaluation it feeds, and it keeps a
  single strict parser as the source of truth for what a `Value` is.
- `Value(data:)` and `Value(json:)` can disagree on edge cases: the
  former is strict (rejects invalid JSON with a `JSONError`), the
  latter is lenient (accepts anything `JSONSerialization` accepts).
  This is documented on both initializers.
