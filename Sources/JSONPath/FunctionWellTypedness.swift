// Well-typedness checks for function expressions (RFC 9535 §2.4.3).
//
// The five standard functions and their signatures, as validated by the
// public JSONPath Compliance Test Suite:
//
//   count(query)        -> number, must be compared, arg must be a query
//   length(query)       -> number, must be compared, arg can be query or
//                           literal, if query then must be singular
//   match(query, str)   -> bool,   must NOT be compared, first arg can be
//                           query or literal, second arg can be string,
//                           number, root-query, or function
//   search(query, str)  -> bool,   must NOT be compared, same as match
//   value(query)        -> value,  must be compared, arg must be a query

import Foundation

/// The five standard function extensions (RFC 9535 §2.4.3).
enum FunctionName: String {
    case count
    case length
    case match
    case search
    case value
}

/// The expected type of a function argument.
enum FunctionArgKind {
    /// Must be a query (not a literal).
    case query
    /// Can be a query or a literal. If a query, singularity may be required.
    case queryOrLiteral
    /// Can be a string literal, number literal, root-query, or function.
    case stringOrValue
}

/// A function signature.
struct FunctionSignature {
    let name: FunctionName
    let arity: Int
    let argKinds: [FunctionArgKind]
    /// Whether the result must be used in a comparison-expr (true)
    /// or a test-expr (false).
    let resultMustBeCompared: Bool
    /// Whether a query argument must be singular (only applies to
    /// `.queryOrLiteral` args that are actually queries).
    let queryMustBeSingular: Bool

    static let all: [FunctionSignature] = [
        .init(name: .count,  arity: 1, argKinds: [.query],
              resultMustBeCompared: true,  queryMustBeSingular: false),
        .init(name: .length, arity: 1, argKinds: [.queryOrLiteral],
              resultMustBeCompared: true,  queryMustBeSingular: true),
        .init(name: .match,  arity: 2, argKinds: [.queryOrLiteral, .stringOrValue],
              resultMustBeCompared: false, queryMustBeSingular: false),
        .init(name: .search, arity: 2, argKinds: [.queryOrLiteral, .stringOrValue],
              resultMustBeCompared: false, queryMustBeSingular: false),
        .init(name: .value,  arity: 1, argKinds: [.query],
              resultMustBeCompared: true,  queryMustBeSingular: false),
    ]

    static func lookup(_ name: String) -> FunctionSignature? {
        all.first { $0.name.rawValue == name }
    }
}

/// Errors for well-typedness violations.
enum WellTypednessError: Error {
    case unknownFunction(name: String)
    case wrongArity(function: String, expected: Int, got: Int)
    case wrongArgType(function: String, argIndex: Int)
    case nonSingularQuery(function: String)
    case resultMustBeCompared(function: String)
    case resultMustNotBeCompared(function: String)
}

/// Extract a `QueryRef` from a function argument, if the argument is a
/// bare query (i.e., a logical expression that is just an existence test).
func extractQuery(from arg: FunctionArgument) -> QueryRef? {
    if case .logical(.exists(let q)) = arg {
        return q
    }
    return nil
}

/// True if the argument is a string or number literal.
func isStringOrNumberLiteral(_ arg: FunctionArgument) -> Bool {
    switch arg {
    case .literal(.string), .literal(.number):
        return true
    default:
        return false
    }
}

/// True if the argument is a query-like expression: a bare query, a
/// nested function call, or any logical expression.
func isQueryLikeArg(_ arg: FunctionArgument) -> Bool {
    switch arg {
    case .logical, .function, .query:
        return true
    case .literal:
        return false
    }
}

extension QueryParser {
    /// Validate a function expression in a test-expr context.
    ///
    /// A test-expr is a function expression that is NOT part of a comparison.
    /// Only functions whose result is a boolean (match, search) may appear
    /// here. Functions whose result must be compared (count, length, value)
    /// are invalid in this context.
    func validateFunctionInTestExpr(_ funcCall: FunctionCall) throws {
        guard let sig = FunctionSignature.lookup(funcCall.name) else {
            throw WellTypednessError.unknownFunction(name: funcCall.name)
        }
        if funcCall.arguments.count != sig.arity {
            throw WellTypednessError.wrongArity(
                function: sig.name.rawValue,
                expected: sig.arity,
                got: funcCall.arguments.count
            )
        }
        try validateFunctionArguments(funcCall, signature: sig)
        if sig.resultMustBeCompared {
            throw WellTypednessError.resultMustBeCompared(
                function: sig.name.rawValue
            )
        }
    }

    /// Validate a function expression in a comparison-expr context.
    ///
    /// A comparison-expr is a function expression that IS part of a comparison
    /// (i.e., it appears on the left or right side of a comparison operator).
    /// Only functions whose result must be compared (count, length, value)
    /// may appear here. Functions whose result must NOT be compared (match,
    /// search) are invalid in this context.
    func validateFunctionInComparison(_ funcCall: FunctionCall) throws {
        guard let sig = FunctionSignature.lookup(funcCall.name) else {
            throw WellTypednessError.unknownFunction(name: funcCall.name)
        }
        if funcCall.arguments.count != sig.arity {
            throw WellTypednessError.wrongArity(
                function: sig.name.rawValue,
                expected: sig.arity,
                got: funcCall.arguments.count
            )
        }
        try validateFunctionArguments(funcCall, signature: sig)
        if !sig.resultMustBeCompared {
            throw WellTypednessError.resultMustNotBeCompared(
                function: sig.name.rawValue
            )
        }
    }

    /// Validate the arguments of a function expression against its signature.
    func validateFunctionArguments(_ funcCall: FunctionCall, signature sig: FunctionSignature) throws {
        for (i, arg) in funcCall.arguments.enumerated() {
            let expectedKind = sig.argKinds[i]
            switch expectedKind {
            case .query:
                // Must be a query, not a literal.
                guard isQueryLikeArg(arg) else {
                    throw WellTypednessError.wrongArgType(
                        function: sig.name.rawValue,
                        argIndex: i
                    )
                }
            case .queryOrLiteral:
                // Can be a query or a literal. If a query, check singularity.
                if isQueryLikeArg(arg) {
                    if sig.queryMustBeSingular {
                        if let q = extractQuery(from: arg) {
                            try validateSingularQuery(q)
                        }
                    }
                }
                // Literals are always OK in this position.
            case .stringOrValue:
                // Can be a string/number literal, root-query, or function.
                if !isStringOrNumberLiteral(arg) && !isQueryLikeArg(arg) {
                    throw WellTypednessError.wrongArgType(
                        function: sig.name.rawValue,
                        argIndex: i
                    )
                }
            }
        }
    }
}
