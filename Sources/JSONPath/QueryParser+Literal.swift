import Foundation

extension QueryParser {
    /// Parse a JSON array literal: `[elem, elem, ...]`.
    mutating func parseArrayLiteral() throws -> [Literal] {
        try enterNesting()
        defer { depth -= 1 }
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
        try enterNesting()
        defer { depth -= 1 }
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
            if chars[pos].isASCIIDigit {
                return try parseNumberLiteral()
            }
            throw QueryError.unexpected(position: pos, got: String(chars[pos]))
        }
    }
}
