// Well-typedness of function expressions (RFC 9535 2.4.3).

/// The five standard function extensions (RFC 9535 2.4.4 to 2.4.8).
enum FunctionName: String {
    case count
    case length
    case match
    case search
    case value

    /// The declared types of the parameters.
    var parameters: [FunctionType] {
        switch self {
        case .length: return [.value]
        case .count, .value: return [.nodes]
        case .match, .search: return [.value, .value]
        }
    }

    /// The declared type of the result.
    var result: FunctionType {
        switch self {
        case .length, .count, .value: return .value
        case .match, .search: return .logical
        }
    }
}

/// The types of RFC 9535 2.4.1.
enum FunctionType: String {
    /// A JSON value or Nothing (ValueType).
    case value
    /// True or false (LogicalType).
    case logical
    /// A list of nodes (NodesType).
    case nodes
}

extension QueryParser {
    /// Checks that `call` is well-typed and has a result of type `expected`:
    /// `.logical` where it is a test by itself, `.value` in a comparison or
    /// as an argument of another function.
    func validateFunction(_ call: JSONPathQuery.FunctionCall, returns expected: FunctionType, at position: Int) throws {
        func fail(_ reason: String) -> JSONPathError {
            .invalidFunction(position: position, reason: reason)
        }
        guard let function = FunctionName(rawValue: call.name) else {
            throw fail("there is no function \(call.name)()")
        }
        let parameters = function.parameters
        guard call.arguments.count == parameters.count else {
            throw fail("\(call.name)() takes \(parameters.count) argument(s), not \(call.arguments.count)")
        }
        guard function.result == expected else {
            throw fail(expected == .logical ? "the result of \(call.name)() must be compared"
                       : "the result of \(call.name)() is true or false, which is not a value")
        }
        for (argument, parameter) in zip(call.arguments, parameters) {
            switch (argument, parameter) {
            case (.query(let query), _), (.logical(.exists(let query)), _):
                // A list of nodes is a value only when it has at most one.
                if parameter == .value { try validateSingularQuery(query, at: position) }
            case (.literal, .value):
                break
            case (.function(let inner), .value):
                try validateFunction(inner, returns: .value, at: position)
            default:
                throw fail("\(call.name)() takes a \(parameter == .nodes ? "query" : "value")")
            }
        }
    }
}
