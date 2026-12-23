// The names of 0.1. `Query`, `Selector`, and `Comparable` have no alias here,
// because it would keep hiding or clashing with the names of Apple's SDKs and
// the standard library.

@available(*, deprecated, renamed: "JSONValue")
public typealias Value = JSONValue

@available(*, deprecated, renamed: "JSONNumber")
public typealias Number = JSONNumber

@available(*, deprecated, renamed: "JSONPathError")
public typealias QueryError = JSONPathError

@available(*, deprecated, renamed: "JSONPathNode")
public typealias ResultNode = JSONPathNode

@available(*, deprecated, renamed: "JSONBridgingError")
public typealias FoundationError = JSONBridgingError

@available(*, deprecated, renamed: "JSONPathQuery.Segment")
public typealias Segment = JSONPathQuery.Segment

@available(*, deprecated, renamed: "JSONPathQuery.Filter")
public typealias FilterExpr = JSONPathQuery.Filter

@available(*, deprecated, renamed: "JSONPathQuery.ComparisonOperator")
public typealias ComparisonOp = JSONPathQuery.ComparisonOperator

@available(*, deprecated, renamed: "JSONPathQuery.Literal")
public typealias Literal = JSONPathQuery.Literal

@available(*, deprecated, renamed: "JSONPathQuery.Subquery")
public typealias QueryRef = JSONPathQuery.Subquery

@available(*, deprecated, renamed: "JSONPathQuery.FunctionCall")
public typealias FunctionCall = JSONPathQuery.FunctionCall

@available(*, deprecated, renamed: "JSONPathQuery.FunctionArgument")
public typealias FunctionArgument = JSONPathQuery.FunctionArgument
