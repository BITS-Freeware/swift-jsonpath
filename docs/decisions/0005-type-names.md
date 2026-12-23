# 0005: Type Names That Don't Clash

## Context

0.1 has public types named `Comparable`, `Selector`, `Query`, `Value`, `Number`, and `Segment`. A file that imports this module can't use the standard library's `Comparable` without writing `Swift.Comparable`. `Selector` and `Query` clash with Objective-C and SwiftData in the same way.

## Decision

- Top-level types say what they belong to: `JSONPathQuery`, `JSONPathError`, `JSONPathNode`, `JSONValue`, `JSONNumber`, and `JSONBridgingError`.
- The parts of a parsed query are inside `JSONPathQuery`: `Segment`, `Selector`, `Filter`, `Operand` (was `Comparable`), `ComparisonOperator`, `Literal`, `Subquery` (was `QueryRef`), `FunctionCall`, and `FunctionArgument`.
- The old names stay as deprecated aliases, except `Comparable`, `Selector`, and `Query`: an alias would clash as the type did.

## Consequences

Code for 0.1 must write `JSONPathQuery` for `Query`. The compiler names the replacement for the others.
