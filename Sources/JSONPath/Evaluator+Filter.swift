// Filter selector evaluation (RFC 9535 2.3.5.2).
//
// Expressions have one of the types of RFC 9535 2.4.1: a Boolean
// (LogicalType), a value or Nothing (ValueType, here `JSONValue?`), or a list of
// nodes (NodesType). The parser has checked that they fit together.

extension Evaluator {
    /// Whether `expression` is true for the node with this value (`@`).
    func test(_ expression: JSONPathQuery.Filter, on current: JSONValue) -> Bool {
        switch expression {
        case .not(let operand):
            return !test(operand, on: current)
        case .and(let a, let b):
            return test(a, on: current) && test(b, on: current)
        case .or(let a, let b):
            return test(a, on: current) || test(b, on: current)
        case .comparison(let op, let left, let right):
            return Self.compare(value(of: left, on: current), op, value(of: right, on: current))
        case .exists(let query):
            return first(of: query, on: current) != nil
        case .function(let call):
            return testFunction(call, on: current)
        }
    }

    // MARK: - Queries

    private func nodes(of query: JSONPathQuery.Subquery, on current: JSONValue) -> [JSONValue] {
        if query.root == .root, let known = absoluteResults[query.id] { return known }
        var result: [JSONValue] = []
        let start = query.root == .root ? root : current
        _ = run(query.segments[...], on: Node(value: start, location: nil)) { node in
            result.append(node.value)
            return true
        }
        if query.root == .root { absoluteResults[query.id] = result }
        return result
    }

    /// The first node only, which is all that a singular query has and an
    /// existence test needs.
    private func first(of query: JSONPathQuery.Subquery, on current: JSONValue) -> JSONValue? {
        if query.root == .root { return nodes(of: query, on: current).first }
        var result: JSONValue?
        _ = run(query.segments[...], on: Node(value: current, location: nil)) { node in
            result = node.value
            return false
        }
        return result
    }

    // MARK: - Values

    private func value(of side: JSONPathQuery.Operand, on current: JSONValue) -> JSONValue? {
        switch side {
        case .literal(let literal): return JSONValue(literal)
        case .query(let query): return first(of: query, on: current)
        case .function(let call): return callFunction(call, on: current)
        }
    }

    private func value(of argument: JSONPathQuery.FunctionArgument, on current: JSONValue) -> JSONValue? {
        switch argument {
        case .literal(let literal): return JSONValue(literal)
        case .query(let query), .logical(.exists(let query)): return first(of: query, on: current)
        case .function(let call): return callFunction(call, on: current)
        case .logical: return nil
        }
    }

    private func nodes(of argument: JSONPathQuery.FunctionArgument, on current: JSONValue) -> [JSONValue] {
        switch argument {
        case .query(let query), .logical(.exists(let query)): return nodes(of: query, on: current)
        case .literal, .function, .logical: return []
        }
    }

    // MARK: - Functions (RFC 9535 2.4)

    /// The functions with a value: `length`, `count`, and `value`.
    private func callFunction(_ call: JSONPathQuery.FunctionCall, on current: JSONValue) -> JSONValue? {
        func number(_ count: Int) -> JSONValue { .number(JSONNumber(.int(Int64(count)))) }
        switch FunctionName(rawValue: call.name) {
        case .length:
            switch value(of: call.arguments[0], on: current) {
            case .string(let string): return number(string.unicodeScalars.count)
            case .array(let elements): return number(elements.count)
            case .object(let members): return number(members.count)
            default: return nil
            }
        case .count:
            return number(nodes(of: call.arguments[0], on: current).count)
        case .value:
            let nodes = nodes(of: call.arguments[0], on: current)
            return nodes.count == 1 ? nodes[0] : nil
        case .match, .search, nil:
            return nil
        }
    }

    /// The functions with a Boolean result: `match` and `search`.
    private func testFunction(_ call: JSONPathQuery.FunctionCall, on current: JSONValue) -> Bool {
        guard let name = FunctionName(rawValue: call.name), name == .match || name == .search,
              case .string(let string)? = value(of: call.arguments[0], on: current),
              case .string(let pattern)? = value(of: call.arguments[1], on: current) else { return false }
        return name == .match ? IRegexp.fullMatch(string, pattern: pattern) : IRegexp.search(string, pattern: pattern)
    }

    // MARK: - Comparisons (RFC 9535 2.3.5.2.2)

    /// Compares two values, or Nothing. Nothing equals only Nothing.
    private static func compare(_ a: JSONValue?, _ op: JSONPathQuery.ComparisonOperator, _ b: JSONValue?) -> Bool {
        switch op {
        case .equal: return a == b
        case .notEqual: return a != b
        case .less: return isLess(a, b)
        case .lessEqual: return isLess(a, b) || a == b
        case .greater: return isLess(b, a)
        case .greaterEqual: return isLess(b, a) || a == b
        }
    }

    /// Only two numbers, or two strings, are ordered. Strings compare by
    /// Unicode scalar value, which is also the order of their UTF-8 bytes.
    private static func isLess(_ a: JSONValue?, _ b: JSONValue?) -> Bool {
        switch (a, b) {
        case (.number(let a), .number(let b)): return a < b
        case (.string(let a), .string(let b)): return a.utf8.lexicographicallyPrecedes(b.utf8)
        default: return false
        }
    }
}

private extension JSONValue {
    init(_ literal: JSONPathQuery.Literal) {
        switch literal {
        case .number(let n): self = .number(n)
        case .string(let s): self = .string(s)
        case .bool(let b): self = .bool(b)
        case .null: self = .null
        case .array(let elements): self = .array(elements.map { JSONValue($0) })
        case .object(let members): self = .object(members.map { ($0.0, JSONValue($0.1)) })
        }
    }
}
