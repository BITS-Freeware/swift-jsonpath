// Filter selector evaluation (RFC 9535 2.3.5.2).
//
// A filter selector `[? expr ]` keeps the nodes for which `expr` is
// true. Expressions combine logical operators (NOT, AND, OR),
// comparisons, existence tests and function calls. Comparisons follow
// RFC 9535 2.3.5.2.2.

/// The binding of `@` and `$` while evaluating a filter.
struct FilterContext {
    /// The document root (`$`).
    let root: Value
    /// The node the filter is applied to (`@`).
    let current: Value
    /// The normalized path of the node the filter is applied to.
    let currentPath: NormalizedPath
}

extension Query {
    /// Applies a filter selector to a value, keeping the nodes for
    /// which the filter expression is true. Each kept node carries the
    /// normalized path of the element it selected.
    func selectFilter(
        _ expr: FilterExpr,
        from value: Value,
        root: Value,
        path: NormalizedPath
    ) throws -> [(NormalizedPath, Value)] {
        switch value {
        case .array(let elements):
            var result: [(NormalizedPath, Value)] = []
            for (i, element) in elements.enumerated() {
                if try evalFilter(expr, in: FilterContext(root: root, current: element, currentPath: path.appending(.index(Int64(i))))) {
                    result.append((path.appending(.index(Int64(i))), element))
                }
            }
            return result
        case .object(let members):
            var result: [(NormalizedPath, Value)] = []
            for (key, memberValue) in members {
                if try evalFilter(expr, in: FilterContext(root: root, current: memberValue, currentPath: path.appending(.member(key)))) {
                    result.append((path.appending(.member(key)), memberValue))
                }
            }
            return result
        default:
            // A filter applied to a non-container selects nothing.
            return []
        }
    }

    /// Evaluates a filter expression to a Boolean.
    private func evalFilter(_ expr: FilterExpr, in ctx: FilterContext) throws -> Bool {
        switch expr {
        case .not(let sub):
            return try !evalFilter(sub, in: ctx)
        case .and(let a, let b):
            return try evalFilter(a, in: ctx) && evalFilter(b, in: ctx)
        case .or(let a, let b):
            return try evalFilter(a, in: ctx) || evalFilter(b, in: ctx)
        case .comparison(let op, let left, let right):
            let l = try evalSide(left, in: ctx)
            let r = try evalSide(right, in: ctx)
            return compare(op, l, r)
        case .exists(let ref):
            return try evalQuery(ref, in: ctx).isEmpty == false
        case .function(let call):
            // Only boolean functions (match, search) reach a test-expr
            // position; parse-time well-typedness rejects the rest.
            let nodes = try evalFunction(call, in: ctx)
            guard nodes.count == 1, case .bool(let b) = nodes[0] else {
                return false
            }
            return b
        }
    }

    /// Evaluates one side of a comparison to a nodelist.
    private func evalSide(_ side: Comparable, in ctx: FilterContext) throws -> [Value] {
        switch side {
        case .literal(let lit):
            return [value(from: lit)]
        case .query(let ref):
            return try evalQuery(ref, in: ctx)
        case .function(let call):
            // Only count, length and value reach a comparison-operand
            // position; parse-time well-typedness rejects match/search.
            return try evalFunction(call, in: ctx)
        }
    }

    /// Evaluates a query reference (relative `@` or absolute `$`) to a
    /// nodelist.
    private func evalQuery(_ ref: QueryRef, in ctx: FilterContext) throws -> [Value] {
        let start: Value
        let startPath: NormalizedPath
        switch ref.root {
        case .current:
            start = ctx.current
            startPath = ctx.currentPath
        case .root:
            start = ctx.root
            startPath = .root
        }
        var nodes: [ResultNode] = []
        try evaluateSegments(ref.segments[...], on: start, root: ctx.root, path: startPath, into: &nodes)
        return nodes.map(\.value)
    }

    // MARK: - Function evaluation (RFC 9535 2.4)

    /// Evaluates a function call to a nodelist.
    ///
    /// `count`, `length` and `value` produce a numeric or value nodelist
    /// for use as a comparison operand; `match` and `search` produce a
    /// single Boolean for use as a test expression. An operand that
    /// resolves to an empty nodelist, or to a value of the wrong type,
    /// yields an empty result so that any comparison is false.
    private func evalFunction(_ call: FunctionCall, in ctx: FilterContext) throws -> [Value] {
        switch FunctionName(rawValue: call.name) {
        case .count:
            let nodes = try evalFunctionArg(call.arguments[0], in: ctx)
            return [.number(Number(.int(Int64(nodes.count))))]
        case .length:
            let nodes = try evalFunctionArg(call.arguments[0], in: ctx)
            guard nodes.count == 1 else { return [] }
            switch nodes[0] {
            case .string(let s):
                return [.number(Number(.int(Int64(s.unicodeScalars.count))))]
            case .array(let a):
                return [.number(Number(.int(Int64(a.count))))]
            default:
                return []
            }
        case .value:
            let nodes = try evalFunctionArg(call.arguments[0], in: ctx)
            guard nodes.count == 1 else { return [] }
            return [nodes[0]]
        case .match, .search:
            let arg1 = try evalFunctionArg(call.arguments[0], in: ctx)
            guard arg1.count == 1, case .string(let s) = arg1[0] else {
                return [.bool(false)]
            }
            let arg2 = try evalFunctionArg(call.arguments[1], in: ctx)
            guard arg2.count == 1, case .string(let pattern) = arg2[0] else {
                return [.bool(false)]
            }
            let result = call.name == "match"
                ? IRegexp.fullMatch(s, pattern: pattern)
                : IRegexp.search(s, pattern: pattern)
            return [.bool(result)]
        case nil:
            return []
        }
    }

    /// Evaluates a function argument to a nodelist.
    private func evalFunctionArg(_ arg: FunctionArgument, in ctx: FilterContext) throws -> [Value] {
        switch arg {
        case .literal(let lit):
            return [value(from: lit)]
        case .query(let ref):
            return try evalQuery(ref, in: ctx)
        case .logical(let expr):
            if case .exists(let ref) = expr {
                return try evalQuery(ref, in: ctx)
            }
            // A non-existence logical expression evaluates to a Boolean.
            let b = try evalFilter(expr, in: ctx)
            return [.bool(b)]
        case .function(let call):
            return try evalFunction(call, in: ctx)
        }
    }

    /// A JSON literal as a value.
    private func value(from literal: Literal) -> Value {
        Self.literalToValue(literal)
    }

    /// Convert a Literal to a Value.
    private static func literalToValue(_ literal: Literal) -> Value {
        switch literal {
        case .number(let n):
            return .number(n)
        case .string(let s):
            return .string(s)
        case .bool(let b):
            return .bool(b)
        case .null:
            return .null
        case .array(let elements):
            return .array(elements.map { literalToValue($0) })
        case .object(let members):
            return .object(members.map { ($0.0, literalToValue($0.1)) })
        }
    }

    // MARK: - Comparisons (RFC 9535 2.3.5.2.2)

    /// Compares two nodelists with a comparison operator.
    private func compare(_ op: ComparisonOp, _ a: [Value], _ b: [Value]) -> Bool {
        let aEmpty = a.isEmpty
        let bEmpty = b.isEmpty
        // If either side is an empty nodelist, only equality can be
        // true, and only when both are empty.
        if aEmpty || bEmpty {
            switch op {
            case .equal:
                return aEmpty && bEmpty
            case .notEqual:
                return !(aEmpty && bEmpty)
            case .less, .lessEqual, .greater, .greaterEqual:
                // < is false; <= and >= reduce to == when a side is
                // empty.
                return op == .lessEqual || op == .greaterEqual ? (aEmpty && bEmpty) : false
            }
        }
        // Both sides are non-empty; comparison operands are singular,
        // so use the single node's value.
        let av = a[0]
        let bv = b[0]
        switch op {
        case .equal:
            return av == bv
        case .notEqual:
            return av != bv
        case .less:
            return valueLess(av, bv)
        case .lessEqual:
            return valueLess(av, bv) || av == bv
        case .greater:
            return valueLess(bv, av)
        case .greaterEqual:
            return valueLess(bv, av) || av == bv
        }
    }

    /// True when `a` is strictly less than `b` under RFC 9535
    /// 2.3.5.2.2 ordering: numbers by mathematical value, strings by
    /// Unicode scalar value (empty string less than any non-empty
    /// string). All other pairs are not ordered.
    private func valueLess(_ a: Value, _ b: Value) -> Bool {
        switch (a, b) {
        case (.number(let an), .number(let bn)):
            return an.doubleValue < bn.doubleValue
        case (.string(let aStr), .string(let bStr)):
            if aStr.isEmpty && !bStr.isEmpty { return true }
            if bStr.isEmpty && !aStr.isEmpty { return false }
            let aScalars = Array(aStr.unicodeScalars)
            let bScalars = Array(bStr.unicodeScalars)
            for (x, y) in zip(aScalars, bScalars) {
                if x < y { return true }
                if x > y { return false }
            }
            return aScalars.count < bScalars.count
        default:
            return false
        }
    }
}
