import Foundation

extension QueryParser {
    mutating func parseFilterExpr() throws -> FilterExpr {
        let expr = try parseLogicalOr()
        // The filter expression is complete. The caller (parseBracketedSelection)
        // handles the closing `]` or a `,` (union of selectors).
        return expr
    }

    mutating func parseLogicalOr() throws -> FilterExpr {
        var left = try parseLogicalAnd()
        while true {
            skipWhitespace()
            if pos + 1 < chars.count && chars[pos] == "|" && chars[pos + 1] == "|" {
                pos += 2
                let right = try parseLogicalAnd()
                left = .or(left, right)
            } else {
                break
            }
        }
        return left
    }

    mutating func parseLogicalAnd() throws -> FilterExpr {
        var left = try parseBasicExpr()
        while true {
            skipWhitespace()
            if pos + 1 < chars.count && chars[pos] == "&" && chars[pos + 1] == "&" {
                pos += 2
                let right = try parseBasicExpr()
                left = .and(left, right)
            } else {
                break
            }
        }
        return left
    }

    /// Parse a basic expression: paren-expr, comparison-expr, or test-expr.
    mutating func parseBasicExpr() throws -> FilterExpr {
        var negated = false
        skipWhitespace()
        if pos < chars.count && chars[pos] == "!" {
            pos += 1
            negated = true
            skipWhitespace()
            if pos < chars.count && chars[pos] == "!" {
                throw QueryError.unexpected(position: pos, got: "!")
            }
        }

        // Check for paren-expr
        if pos < chars.count && chars[pos] == "(" {
            pos += 1
            skipWhitespace()
            let inner = try parseLogicalOr()
            skipWhitespace()
            guard pos < chars.count && chars[pos] == ")" else {
                throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            pos += 1
            let expr: FilterExpr = negated ? .not(inner) : inner
            return expr
        }

        // Parse the left side as a "comparable candidate"
        let savePos = pos
        let left = try parseComparableCandidate()

        // Check for a comparison operator
        skipWhitespace()
        if let op = try parseComparisonOp() {
            // It's a comparison-expr: verify left is a valid comparable
            try validateComparable(left, at: savePos)
            let right = try parseComparable()
            var expr = FilterExpr.comparison(op, left, right)
            if negated { expr = .not(expr) }
            return expr
        }

        // No comparison op: must be a valid test-expr
        // A literal is not a valid test-expr
        if case .literal = left {
            throw QueryError.invalidFilter(position: savePos)
        }
        var expr: FilterExpr
        if case .query(let q) = left {
            expr = .exists(q)
        } else if case .function(let f) = left {
            try validateFunctionInTestExpr(f)
            expr = .function(f)
        } else {
            throw QueryError.invalidFilter(position: savePos)
        }
        if negated { expr = .not(expr) }
        return expr
    }

    mutating func parseComparisonOp() throws -> ComparisonOp? {
        skipWhitespace()
        if pos + 1 < chars.count {
            let two = String(chars[pos..<pos+2])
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
    mutating func parseComparableCandidate() throws -> Comparable {
        skipWhitespace()
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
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
        case "[":
            return .literal(.array(try parseArrayLiteral()))
        case "{":
            return .literal(.object(try parseObjectLiteral()))
        default:
            if chars[pos].isNumber {
                return .literal(try parseNumberLiteral())
            }
            if isFunctionNameStart(chars[pos]) {
                let funcCall = try parseFunctionExpr()
                return .function(funcCall)
            }
            throw QueryError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    /// Parse a comparable (for the right side of a comparison).
    /// The query must be a singular-query.
    mutating func parseComparable() throws -> Comparable {
        skipWhitespace()
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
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
            try validateSingularQuery(query)
            return .query(query)
        case "-":
            return .literal(try parseNumberLiteral())
        case "[":
            return .literal(.array(try parseArrayLiteral()))
        case "{":
            return .literal(.object(try parseObjectLiteral()))
        default:
            if chars[pos].isNumber {
                return .literal(try parseNumberLiteral())
            }
            if isFunctionNameStart(chars[pos]) {
                let funcCall = try parseFunctionExpr()
                return .function(funcCall)
            }
            throw QueryError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    /// Parse a JSON array literal: `[elem, elem, ...]`.
    mutating func parseArrayLiteral() throws -> [Literal] {
        // pos is at `[`
        pos += 1
        skipWhitespace()
        if pos < chars.count && chars[pos] == "]" {
            pos += 1
            return []
        }
        var elements: [Literal] = []
        while true {
            skipWhitespace()
            elements.append(try parseLiteralValue())
            skipWhitespace()
            guard pos < chars.count else {
                throw QueryError.unexpected(position: pos, got: "end of input")
            }
            if chars[pos] == "," {
                pos += 1
            } else if chars[pos] == "]" {
                pos += 1
                return elements
            } else {
                throw QueryError.unexpected(position: pos, got: String(chars[pos]))
            }
        }
    }

    /// Parse a JSON object literal: `{"key": value, ...}`.
    mutating func parseObjectLiteral() throws -> [(String, Literal)] {
        // pos is at `{`
        pos += 1
        skipWhitespace()
        if pos < chars.count && chars[pos] == "}" {
            pos += 1
            return []
        }
        var members: [(String, Literal)] = []
        while true {
            skipWhitespace()
            guard pos < chars.count && (chars[pos] == "\"" || chars[pos] == "'") else {
                throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            let key = try parseStringLiteral()
            skipWhitespace()
            guard pos < chars.count && chars[pos] == ":" else {
                throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            pos += 1
            skipWhitespace()
            let value = try parseLiteralValue()
            members.append((key, value))
            skipWhitespace()
            guard pos < chars.count else {
                throw QueryError.unexpected(position: pos, got: "end of input")
            }
            if chars[pos] == "," {
                pos += 1
            } else if chars[pos] == "}" {
                pos += 1
                return members
            } else {
                throw QueryError.unexpected(position: pos, got: String(chars[pos]))
            }
        }
    }

    /// Parse a single JSON literal value (any kind, including nested arrays/objects).
    mutating func parseLiteralValue() throws -> Literal {
        skipWhitespace()
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
        }
        switch chars[pos] {
        case "\"", "'":
            return .string(try parseStringLiteral())
        case "t":
            try matchKeyword("true")
            return .bool(true)
        case "f":
            try matchKeyword("false")
            return .bool(false)
        case "n":
            try matchKeyword("null")
            return .null
        case "-":
            return try parseNumberLiteral()
        case "[":
            return .array(try parseArrayLiteral())
        case "{":
            return .object(try parseObjectLiteral())
        default:
            if chars[pos].isNumber {
                return try parseNumberLiteral()
            }
            throw QueryError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    /// Validate that a query is a valid comparable (literal, singular-query, or function-expr).
    func validateComparable(_ comp: Comparable, at position: Int) throws {
        switch comp {
        case .literal:
            break
        case .query(let q):
            try validateSingularQuery(q)
        case .function(let f):
            try validateFunctionInComparison(f)
        }
    }

    /// Validate that a query is a singular-query (selects exactly one value).
    /// A query is singular if every segment is a child segment that selects
    /// exactly one value: a single name or index selector. Descendant
    /// segments, wildcards, slices, filters, and multi-selector unions are
    /// not singular.
    func validateSingularQuery(_ query: QueryRef) throws {
        for segment in query.segments {
            // A descendant segment can match values at any depth, so it is
            // never singular.
            guard segment.kind == .child else {
                throw QueryError.nonSingular(position: 0)
            }
            guard segment.selectors.count == 1 else {
                throw QueryError.nonSingular(position: 0)
            }
            switch segment.selectors[0] {
            case .name, .index:
                break
            case .wildcard, .slice, .filter:
                throw QueryError.nonSingular(position: 0)
            }
        }
    }

    // MARK: Query parsing

    /// Parse a filter-query: `@` or `$` followed by any segments.
    mutating func parseFilterQuery() throws -> QueryRef {
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
        }

        let root: QueryRef.Root
        if chars[pos] == "@" {
            root = .current
            pos += 1
        } else if chars[pos] == "$" {
            root = .root
            pos += 1
        } else {
            throw QueryError.unexpected(position: pos, got: String(chars[pos]))
        }

        var segments: [Segment] = []
        while pos < chars.count {
            skipWhitespace()
            if pos >= chars.count { break }

            if chars[pos] == "." {
                pos += 1
                let descendant = pos < chars.count && chars[pos] == "."
                if descendant {
                    pos += 1
                    if pos < chars.count && chars[pos] == "*" {
                        pos += 1
                        segments.append(Segment(kind: .descendant, selectors: [.wildcard]))
                    } else if pos < chars.count && chars[pos] == "[" {
                        let selectors = try parseBracketedSelection()
                        segments.append(Segment(kind: .descendant, selectors: selectors))
                    } else {
                        let name = try parseMemberName()
                        segments.append(Segment(kind: .descendant, selectors: [.name(name)]))
                    }
                } else if pos < chars.count && chars[pos] == "*" {
                    pos += 1
                    segments.append(Segment(kind: .child, selectors: [.wildcard]))
                } else {
                    let name = try parseMemberName()
                    segments.append(Segment(kind: .child, selectors: [.name(name)]))
                }
            } else if chars[pos] == "[" {
                let selectors = try parseBracketedSelection()
                segments.append(Segment(kind: .child, selectors: selectors))
            } else {
                break
            }
        }

        return QueryRef(root: root, segments: segments)
    }

    // MARK: Function expressions

}
