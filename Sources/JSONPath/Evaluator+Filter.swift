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
}

extension Query {
    /// Applies a filter selector to a value, keeping the nodes for
    /// which the filter expression is true.
    func selectFilter(
        _ expr: FilterExpr,
        from value: Value,
        root: Value
    ) throws -> [Value] {
        switch value {
        case .array(let elements):
            return try elements.filter { try evalFilter(expr, in: FilterContext(root: root, current: $0)) }
        case .object(let members):
            return try members.map(\.1).filter { try evalFilter(expr, in: FilterContext(root: root, current: $0)) }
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
        case .function:
            throw QueryError.notImplemented
        }
    }

    /// Evaluates one side of a comparison to a nodelist.
    private func evalSide(_ side: Comparable, in ctx: FilterContext) throws -> [Value] {
        switch side {
        case .literal(let lit):
            return [value(from: lit)]
        case .query(let ref):
            return try evalQuery(ref, in: ctx)
        case .function:
            throw QueryError.notImplemented
        }
    }

    /// Evaluates a query reference (relative `@` or absolute `$`) to a
    /// nodelist.
    private func evalQuery(_ ref: QueryRef, in ctx: FilterContext) throws -> [Value] {
        let start: Value
        switch ref.root {
        case .current:
            start = ctx.current
        case .root:
            start = ctx.root
        }
        var nodes: [ResultNode] = []
        try evaluateSegments(ref.segments, on: start, root: ctx.root, into: &nodes)
        return nodes.map(\.value)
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
