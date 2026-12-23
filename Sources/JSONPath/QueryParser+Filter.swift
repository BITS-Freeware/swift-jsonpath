import Foundation

extension QueryParser {
    mutating func parseFilterExpr() throws -> JSONPathQuery.Filter {
        let expr = try parseLogicalOr()
        // The filter expression is complete. The caller (parseBracketedSelection)
        // handles the closing `]` or a `,` (union of selectors).
        return expr
    }

    mutating func parseLogicalOr() throws -> JSONPathQuery.Filter {
        var operands = [try parseLogicalAnd()]
        while true {
            skipWhitespace()
            if pos + 1 < chars.count && chars[pos] == "|" && chars[pos + 1] == "|" {
                pos += 2
                operands.append(try parseLogicalAnd())
            } else {
                break
            }
        }
        return Self.balanced(operands[...], JSONPathQuery.Filter.or)
    }

    mutating func parseLogicalAnd() throws -> JSONPathQuery.Filter {
        var operands = [try parseBasicExpr()]
        while true {
            skipWhitespace()
            if pos + 1 < chars.count && chars[pos] == "&" && chars[pos + 1] == "&" {
                pos += 2
                operands.append(try parseBasicExpr())
            } else {
                break
            }
        }
        return Self.balanced(operands[...], JSONPathQuery.Filter.and)
    }

    /// Joins `a || b || c ...` (or `&&`) into a balanced tree. Both
    /// operators are associative and side-effect free, so the shape does
    /// not change the result, but a left-leaning tree of a long chain was
    /// as deep as the chain and overflowed the stack when evaluated.
    static func balanced(
        _ items: ArraySlice<JSONPathQuery.Filter>,
        _ join: (JSONPathQuery.Filter, JSONPathQuery.Filter) -> JSONPathQuery.Filter
    ) -> JSONPathQuery.Filter {
        if items.count == 1 { return items[items.startIndex] }
        let mid = items.startIndex + items.count / 2
        return join(balanced(items[..<mid], join), balanced(items[mid...], join))
    }

    /// Parse a basic expression: paren-expr, comparison-expr, or test-expr.
    mutating func parseBasicExpr() throws -> JSONPathQuery.Filter {
        try enterNesting()
        defer { depth -= 1 }
        var negated = false
        skipWhitespace()
        if pos < chars.count && chars[pos] == "!" {
            pos += 1
            negated = true
            skipWhitespace()
            if pos < chars.count && chars[pos] == "!" {
                throw JSONPathError.unexpected(position: pos, got: "!")
            }
        }

        // Check for paren-expr
        if pos < chars.count && chars[pos] == "(" {
            pos += 1
            skipWhitespace()
            let inner = try parseLogicalOr()
            skipWhitespace()
            guard pos < chars.count && chars[pos] == ")" else {
                throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            pos += 1
            let expr: JSONPathQuery.Filter = negated ? .not(inner) : inner
            return expr
        }

        // Parse the left side as a "comparable candidate"
        let savePos = pos
        let left = try parseComparableCandidate()

        // Check for a comparison operator
        skipWhitespace()
        let opPos = pos
        if let op = parseComparisonOp() {
            // `!` applies to a test or to parentheses, not to a comparison.
            if negated { throw JSONPathError.invalidFilter(position: opPos) }
            try validateComparable(left, at: savePos)
            skipWhitespace()
            let rightPos = pos
            let right = try parseComparableCandidate()
            try validateComparable(right, at: rightPos)
            return .comparison(op, left, right)
        }

        // No comparison op: must be a valid test-expr
        // A literal is not a valid test-expr
        if case .literal = left {
            throw JSONPathError.invalidFilter(position: savePos)
        }
        var expr: JSONPathQuery.Filter
        if case .query(let q) = left {
            expr = .exists(q)
        } else if case .function(let f) = left {
            try validateFunction(f, returns: .logical, at: savePos)
            expr = .function(f)
        } else {
            throw JSONPathError.invalidFilter(position: savePos)
        }
        if negated { expr = .not(expr) }
        return expr
    }

    mutating func parseComparisonOp() -> JSONPathQuery.ComparisonOperator? {
        if pos + 1 < chars.count {
            let two = String(scalars: chars[pos..<pos+2])
            switch two {
            case "==": pos += 2; return .equal
            case "!=": pos += 2; return .notEqual
            case "<=": pos += 2; return .lessEqual
            case ">=": pos += 2; return .greaterEqual
            default: break
            }
        }
        if pos < chars.count {
            switch chars[pos] {
            case "<": pos += 1; return .less
            case ">": pos += 1; return .greater
            default: break
            }
        }
        return nil
    }

    /// Parse a comparable candidate: literal, query (greedy), or function-expr.
    /// The query is parsed greedily as a filter-query; validation as a
    /// singular-query happens later if it's used in a comparison.
    mutating func parseComparableCandidate() throws -> JSONPathQuery.Operand {
        skipWhitespace()
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
        }

        switch chars[pos] {
        case "\"", "'":
            let s = try parseStringLiteral()
            return .literal(.string(s))
        case "t":
            try matchKeyword("true")
            return .literal(.bool(true))
        case "f":
            try matchKeyword("false")
            return .literal(.bool(false))
        case "n":
            try matchKeyword("null")
            return .literal(.null)
        case "@", "$":
            let query = try parseFilterQuery()
            return .query(query)
        case "-":
            return .literal(try parseNumberLiteral())
        default:
            if chars[pos].isASCIIDigit {
                return .literal(try parseNumberLiteral())
            }
            if isFunctionNameStart(chars[pos]) {
                let funcCall = try parseFunctionExpr()
                return .function(funcCall)
            }
            throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    /// Validate that a query is a valid comparable (literal, singular-query, or function-expr).
    func validateComparable(_ comp: JSONPathQuery.Operand, at position: Int) throws {
        switch comp {
        case .literal:
            break
        case .query(let q):
            try validateSingularQuery(q, at: position)
        case .function(let f):
            try validateFunction(f, returns: .value, at: position)
        }
    }

    /// Validate that a query is a singular-query (selects exactly one value).
    /// A query is singular if every segment is a child segment that selects
    /// exactly one value: a single name or index selector. Descendant
    /// segments, wildcards, slices, filters, and multi-selector unions are
    /// not singular.
    func validateSingularQuery(_ query: JSONPathQuery.Subquery, at position: Int) throws {
        for segment in query.segments {
            // A descendant segment can match values at any depth, so it is
            // never singular.
            guard segment.kind == .child else {
                throw JSONPathError.nonSingular(position: position)
            }
            guard segment.selectors.count == 1 else {
                throw JSONPathError.nonSingular(position: position)
            }
            switch segment.selectors[0] {
            case .name, .index:
                break
            case .wildcard, .slice, .filter:
                throw JSONPathError.nonSingular(position: position)
            }
        }
    }

    // MARK: Query parsing

    /// Parse a filter-query: `@` or `$` followed by any segments.
    mutating func parseFilterQuery() throws -> JSONPathQuery.Subquery {
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
        }

        let root: JSONPathQuery.Subquery.Root
        if chars[pos] == "@" {
            root = .current
            pos += 1
        } else if chars[pos] == "$" {
            root = .root
            pos += 1
        } else {
            throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
        }

        var segments: [JSONPathQuery.Segment] = []
        while pos < chars.count {
            skipWhitespace()
            if pos >= chars.count { break }

            guard chars[pos] == "." || chars[pos] == "[" else { break }
            segments.append(try parseSegment())
        }

        queryCount += 1
        return JSONPathQuery.Subquery(root: root, segments: segments, id: queryCount)
    }
}
