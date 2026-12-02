/// A parsed JSONPath query (RFC 9535).
///
/// M0 stub: parsing accepts any non-empty source; evaluation is not
/// implemented yet. The conformance harness tracks this.
public struct Query {
    /// The query source text.
    public let source: String

    /// Parses `source` into a query.
    ///
    /// - Throws: `QueryError` if the source is not a valid query.
    public init(_ source: String) throws {
        guard !source.isEmpty else {
            throw QueryError.emptyQuery
        }
        self.source = source
    }
}

/// Errors thrown while parsing a query.
public enum QueryError: Error, Equatable {
    /// The source is empty.
    case emptyQuery
    /// The source is not a valid query.
    case invalidQuery
    /// The feature is not implemented yet.
    case notImplemented
}
