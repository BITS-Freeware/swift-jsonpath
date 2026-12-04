# 0004: Nesting-depth limits

## Context

The JSON reader and the query parser are recursive. Input nested 100,000
deep overflowed the stack and killed the process.

## Decision

Both count nesting and throw an ordinary error when a limit is passed:
`JSONReader` and `Value(data:)` default to 512 (`JSONError.Kind.nestingTooDeep`),
`Query.init` to 256 (`QueryError.nestingTooDeep`). Both limits are
parameters with defaults, so existing calls compile unchanged. The query
limit counts parenthesised groups, bracketed selections (nested filter
queries), function calls and array/object literals. Evaluation recursion
is bounded by these limits for parsed input. Values built by hand in code
are not limited.

## Consequences

Adding enum cases is a source change for callers that switch exhaustively
over `QueryError`; it is recorded in the changelog. Depth also bounds the
per-result normalized-path cost to O(512^2) in the worst case.
