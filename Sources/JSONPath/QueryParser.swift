import Foundation

// MARK: - I-JSON integer range

/// The I-JSON integer range: -(2^53)+1 ... 2^53-1 inclusive.
let ijsonMin: Int64 = -(1 << 53) + 1
let ijsonMax: Int64 = (1 << 53) - 1

// MARK: - QueryParser

/// A recursive-descent parser for JSONPath queries (RFC 9535).
struct QueryParser {
    /// The query as Unicode scalars. RFC 9535 is defined over scalars;
    /// Swift `Character`s would join a quote or CR with what follows.
    /// Error positions are scalar offsets.
    let chars: [Unicode.Scalar]
    let source: String
    var pos: Int = 0
    let maxNestingDepth: Int
    var depth = 0

    init(_ source: String, maxNestingDepth: Int = Query.defaultMaxNestingDepth) {
        self.chars = Array(source.unicodeScalars)
        self.source = source
        self.maxNestingDepth = maxNestingDepth
    }

    /// Call at the start of every recursive production, with
    /// `defer { depth -= 1 }` right after, so deep input throws instead
    /// of overflowing the stack.
    mutating func enterNesting() throws {
        depth += 1
        if depth > maxNestingDepth {
            throw QueryError.nestingTooDeep(position: pos)
        }
    }

    // MARK: Entry point

    mutating func parse() throws -> Query {
        guard pos < chars.count else {
            throw QueryError.emptyQuery
        }
        guard chars[pos] == "$" else {
            throw QueryError.missingRoot
        }
        pos += 1

        var segments: [Segment] = []
        while pos < chars.count {
            // Whitespace is allowed between segments (and after the root),
            // but not at the end of the query.
            skipWhitespace()
            if pos >= chars.count {
                // We only reach here if there was trailing whitespace
                // (the loop condition said pos < count before skipping).
                throw QueryError.unexpected(position: pos, got: "end of input")
            }
            let segment = try parseSegment()
            segments.append(segment)
        }

        return Query(source: source, segments: segments)
    }

    // MARK: Segment parsing

    mutating func parseSegment() throws -> Segment {
        if pos + 1 < chars.count && chars[pos] == "." && chars[pos + 1] == "." {
            pos += 2
            let selectors = try parseDescendantSelector()
            return Segment(kind: .descendant, selectors: selectors)
        } else if pos < chars.count && chars[pos] == "." {
            pos += 1
            let selector = try parseDotSelector()
            return Segment(kind: .child, selectors: [selector])
        } else if pos < chars.count && chars[pos] == "[" {
            let selectors = try parseBracketedSelection()
            return Segment(kind: .child, selectors: selectors)
        } else {
            throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
    }

    mutating func parseDotSelector() throws -> Selector {
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
        }
        if chars[pos] == "*" {
            pos += 1
            return .wildcard
        }
        let name = try parseMemberName()
        return .name(name)
    }

    mutating func parseDescendantSelector() throws -> [Selector] {
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
        }
        if chars[pos] == "*" {
            pos += 1
            return [.wildcard]
        } else if chars[pos] == "[" {
            return try parseBracketedSelection()
        } else {
            let name = try parseMemberName()
            return [.name(name)]
        }
    }

    mutating func parseBracketedSelection() throws -> [Selector] {
        try enterNesting()
        defer { depth -= 1 }
        guard pos < chars.count && chars[pos] == "[" else {
            throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
        pos += 1

        var selectors: [Selector] = []
        skipWhitespace()

        if pos < chars.count && chars[pos] == "]" {
            throw QueryError.unexpected(position: pos, got: "]")
        }

        while true {
            let selector = try parseSelector()
            selectors.append(selector)
            skipWhitespace()
            guard pos < chars.count else {
                throw QueryError.unexpected(position: pos, got: "end of input")
            }
            if chars[pos] == "," {
                pos += 1
                skipWhitespace()
            } else if chars[pos] == "]" {
                pos += 1
                break
            } else {
                throw QueryError.unexpected(position: pos, got: String(chars[pos]))
            }
        }

        return selectors
    }

    mutating func parseSelector() throws -> Selector {
        guard pos < chars.count else {
            throw QueryError.unexpected(position: pos, got: "end of input")
        }

        switch chars[pos] {
        case "*":
            pos += 1
            return .wildcard
        case "?":
            pos += 1
            skipWhitespace()
            let expr = try parseFilterExpr()
            return .filter(expr)
        case "\"", "'":
            let name = try parseStringLiteral()
            return .name(name)
        case "-":
            return try parseIndexOrSlice(negative: true)
        case ":":
            return try parseSlice(start: nil)
        default:
            if chars[pos].isASCIIDigit {
                return try parseIndexOrSlice(negative: false)
            }
            throw QueryError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    mutating func parseIndexOrSlice(negative: Bool) throws -> Selector {
        let start = pos
        var value: Int64 = 0
        var isNegative = false

        if negative {
            guard pos < chars.count && chars[pos] == "-" else {
                throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            pos += 1
            isNegative = true
        }

        if pos >= chars.count || !chars[pos].isASCIIDigit {
            throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }

        if chars[pos] == "0" {
            if pos + 1 < chars.count && chars[pos + 1].isASCIIDigit {
                throw QueryError.invalidNumber(position: start)
            }
            pos += 1
            value = 0
        } else {
            var digits = ""
            while pos < chars.count && chars[pos].isASCIIDigit {
                digits.unicodeScalars.append(chars[pos])
                pos += 1
            }
            guard let v = Int64(digits) else {
                throw QueryError.invalidNumber(position: start)
            }
            value = v
        }

        // `-0` is not a valid index or slice value (RFC 9535: the minus sign
        // must be followed by a non-zero integer).
        if isNegative && value == 0 {
            throw QueryError.invalidNumber(position: start)
        }

        // Whitespace is allowed between the start integer and the `:`
        // (e.g. `$[1 :5:2]`).
        skipWhitespace()
        let intVal = isNegative ? -value : value
        // The I-JSON range applies to both plain indices and slice starts.
        guard intVal >= ijsonMin && intVal <= ijsonMax else {
            throw QueryError.outOfRange(position: start)
        }
        if pos < chars.count && chars[pos] == ":" {
            return try parseSlice(start: intVal)
        }
        return .index(intVal)
    }

    mutating func parseSlice(start: Int64?) throws -> Selector {
        // Consume the first `:`.
        if start != nil {
            // We are already past the start integer; the `:` is at pos.
            pos += 1
        } else {
            // We are at the `:` (e.g. `$[:]`, `$[:2]`).
            guard pos < chars.count && chars[pos] == ":" else {
                throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            pos += 1
        }
        var end: Int64? = nil
        var step: Int64? = nil

        skipWhitespace()
        if pos < chars.count && chars[pos] != ":" && chars[pos] != "]" {
            end = try parseSliceInt()
            skipWhitespace()
            if pos < chars.count && chars[pos] == ":" {
                pos += 1
                skipWhitespace()
                if pos < chars.count && chars[pos] != "]" {
                    step = try parseSliceInt()
                }
            }
        } else if pos < chars.count && chars[pos] == ":" {
            pos += 1
            skipWhitespace()
            if pos < chars.count && chars[pos] != "]" {
                step = try parseSliceInt()
            }
        }

        skipWhitespace()
        guard pos < chars.count && chars[pos] == "]" else {
            throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
        // The closing `]` is consumed by the caller (parseBracketedSelection),
        // which owns the bracketed-selection loop.

        return .slice(start: start, end: end, step: step)
    }

    mutating func parseSliceInt() throws -> Int64 {
        let start = pos
        var isNegative = false

        if pos < chars.count && chars[pos] == "-" {
            pos += 1
            isNegative = true
        }

        if pos >= chars.count || !chars[pos].isASCIIDigit {
            throw QueryError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }

        if chars[pos] == "0" {
            if pos + 1 < chars.count && chars[pos + 1].isASCIIDigit {
                throw QueryError.invalidNumber(position: start)
            }
            pos += 1
            if isNegative {
                // `-0` is not a valid slice value.
                throw QueryError.invalidNumber(position: start)
            }
            return 0
        }

        var digits = ""
        while pos < chars.count && chars[pos].isASCIIDigit {
            digits.unicodeScalars.append(chars[pos])
            pos += 1
        }
        guard let v = Int64(digits) else {
            throw QueryError.invalidNumber(position: start)
        }
        let value = isNegative ? -v : v
        guard value >= ijsonMin && value <= ijsonMax else {
            throw QueryError.outOfRange(position: start)
        }
        return value
    }

    // MARK: Filter expression parsing

}

extension Unicode.Scalar {
    /// True for the ASCII digits `0`-`9` only (RFC 9535 `DIGIT`).
    var isASCIIDigit: Bool { value >= 0x30 && value <= 0x39 }

    /// True for `a`-`z` (RFC 9535 `LCALPHA`).
    var isLowercaseASCII: Bool { value >= 0x61 && value <= 0x7A }

    /// True for `A`-`Z` and `a`-`z` (RFC 9535 `ALPHA`).
    var isASCIILetter: Bool { isLowercaseASCII || (value >= 0x41 && value <= 0x5A) }

    /// True for `0`-`9`, `A`-`F` and `a`-`f`.
    var isASCIIHexDigit: Bool {
        isASCIIDigit || (value >= 0x41 && value <= 0x46) || (value >= 0x61 && value <= 0x66)
    }
}

extension String {
    /// A string made of the given scalars.
    init(scalars: ArraySlice<Unicode.Scalar>) {
        self.init(String.UnicodeScalarView(scalars))
    }
}
