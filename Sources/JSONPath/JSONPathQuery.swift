// The abstract syntax tree of a JSONPath query (RFC 9535).
//
// A query is a root identifier followed by a sequence of segments.
// Each segment is either a child segment or a descendant segment, and
// each carries one or more selectors.

/// A parsed JSONPath query.
public struct JSONPathQuery: Sendable, CustomStringConvertible {
    /// The original source text.
    public let source: String
    /// The parsed segments, in order.
    public let segments: [Segment]

    public var description: String { source }

    init(source: String, segments: [Segment]) {
        self.source = source
        self.segments = segments
    }

    /// The default limit on nesting inside a query (parenthesised
    /// groups, nested filter queries, and function calls).
    public static let defaultMaxNestingDepth = 256

    /// Parses `source` into a query, with the default nesting limit.
    ///
    /// - Throws: `JSONPathError` if the source is not a valid query.
    public init(_ source: String) throws {
        try self.init(source, maxNestingDepth: JSONPathQuery.defaultMaxNestingDepth)
    }

    /// Parses `source` into a query.
    ///
    /// - Parameter maxNestingDepth: how deeply the query may nest before
    ///   parsing fails with `JSONPathError.nestingTooDeep`.
    /// - Throws: `JSONPathError` if the source is not a valid query.
    public init(_ source: String, maxNestingDepth: Int) throws {
        var parser = QueryParser(source, maxNestingDepth: maxNestingDepth)
        self = try parser.parse()
    }
}

// MARK: - The parts of a query

extension JSONPathQuery {
    /// One segment: a child (`.` / `[...]`) or descendant (`..`) segment.
    public struct Segment: Sendable {
        public enum Kind: Sendable {
            case child
            case descendant
        }

        public let kind: Kind
        /// The selectors in this segment, in order.
        public let selectors: [Selector]
    }

    /// A single selector.
    public indirect enum Selector: Sendable {
        /// A name selector: a string literal (or bare-name shorthand).
        case name(String)
        /// The wildcard selector `*`.
        case wildcard
        /// An index selector: an integer in the I-JSON range.
        case index(Int64)
        /// A slice selector `start:end:step`; each part optional.
        case slice(start: Int64?, end: Int64?, step: Int64?)
        /// A filter selector `?<expr>`.
        case filter(Filter)
    }

    /// A filter expression (the logical expression inside `[? ... ]`).
    public indirect enum Filter: Sendable {
        /// A logical NOT applied to a sub-expression.
        case not(Filter)
        /// A logical AND of two sub-expressions.
        case and(Filter, Filter)
        /// A logical OR of two sub-expressions.
        case or(Filter, Filter)
        /// A comparison `left op right`.
        case comparison(ComparisonOperator, Operand, Operand)
        /// An existence test: a filter query (relative or absolute).
        case exists(Subquery)
        /// A function call (a function expression).
        case function(FunctionCall)
    }

    /// A comparison operator.
    public enum ComparisonOperator: Equatable, Sendable {
        case equal, notEqual, less, lessEqual, greater, greaterEqual
    }

    /// The two sides of a comparison.
    public indirect enum Operand: Sendable {
        /// A JSON literal.
        case literal(Literal)
        /// A singular query (relative or absolute).
        case query(Subquery)
        /// A function expression.
        case function(FunctionCall)
    }

    /// A literal of a filter: a number, a string, `true`, `false`, or `null`.
    /// RFC 9535 has no array and object literals, so the parser never makes
    /// those two.
    public enum Literal: Sendable {
        case number(JSONNumber)
        case string(String)
        case bool(Bool)
        case null
        case array([Literal])
        case object([(String, Literal)])
    }

    /// A query reference inside a filter: relative (`@`) or absolute (`$`).
    public struct Subquery: Sendable {
        public enum Root: Sendable {
            case current   // @
            case root      // $
        }

        public let root: Root
        /// The segments of the referenced query, reusing the main query's
        /// segment model so descendant (`..`) segments are preserved.
        public let segments: [Segment]
        /// A number of its own among the filter queries of one query.
        let id: Int
    }

    /// A function call: `name(args)`.
    public struct FunctionCall: Sendable {
        public let name: String
        /// The arguments, in order.
        public let arguments: [FunctionArgument]
    }

    /// A function argument: a literal, a query, a logical expression, or
    /// a nested function call.
    public indirect enum FunctionArgument: Sendable {
        case literal(Literal)
        case query(Subquery)
        case logical(Filter)
        case function(FunctionCall)
    }
}

extension JSONPathQuery.Literal: Equatable {
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.number(let a), .number(let b)):
            return a == b
        case (.string(let a), .string(let b)):
            return a.hasSameScalars(as: b)
        case (.bool(let a), .bool(let b)):
            return a == b
        case (.null, .null):
            return true
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return false }
            for (x, y) in zip(a, b) where x != y { return false }
            return true
        case (.object(let a), .object(let b)):
            // RFC 9535 2.3.5.2.2: objects are equal when they have
            // the same members in the same order.
            guard a.count == b.count else { return false }
            for (x, y) in zip(a, b) where !x.0.hasSameScalars(as: y.0) || x.1 != y.1 { return false }
            return true
        default:
            return false
        }
    }
}

/// Errors thrown while parsing a query.
public enum JSONPathError: Error, Equatable, Sendable {
    /// The source is empty.
    case emptyQuery
    /// The source does not start with the root identifier `$`.
    case missingRoot
    /// An unexpected character or token at `position` (0-based).
    case unexpected(position: Int, got: String)
    /// An unterminated string literal starting at `position`.
    case unterminatedString(position: Int)
    /// An invalid escape sequence at `position`.
    case invalidEscape(position: Int)
    /// An invalid `\u` escape at `position`.
    case invalidUnicodeEscape(position: Int)
    /// An index or slice value outside the I-JSON range at `position`.
    case outOfRange(position: Int)
    /// A number literal that is not a valid JSON number at `position`.
    case invalidNumber(position: Int)
    /// A filter expression that is not a valid logical expression.
    case invalidFilter(position: Int)
    /// A comparison operand that is not a singular query at `position`.
    case nonSingular(position: Int)
    /// A function expression that does not exist or is not well-typed
    /// (RFC 9535 2.4.3), such as `count(1)`.
    case invalidFunction(position: Int, reason: String)
    /// No longer used.
    case notImplemented
    /// The query nests deeper than the parser's limit, at `position`.
    case nestingTooDeep(position: Int)
}
