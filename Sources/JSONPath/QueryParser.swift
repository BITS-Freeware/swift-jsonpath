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
    /// How many filter queries were parsed, to number them.
    var queryCount = 0

    init(_ source: String, maxNestingDepth: Int = JSONPathQuery.defaultMaxNestingDepth) {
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
            throw JSONPathError.nestingTooDeep(position: pos)
        }
    }

    // MARK: Entry point

    mutating func parse() throws -> JSONPathQuery {
        guard pos < chars.count else {
            throw JSONPathError.emptyQuery
        }
        guard chars[pos] == "$" else {
            throw JSONPathError.missingRoot
        }
        pos += 1

        var segments: [JSONPathQuery.Segment] = []
        while pos < chars.count {
            // Whitespace is allowed between segments (and after the root),
            // but not at the end of the query.
            skipWhitespace()
            if pos >= chars.count {
                // We only reach here if there was trailing whitespace
                // (the loop condition said pos < count before skipping).
                throw JSONPathError.unexpected(position: pos, got: "end of input")
            }
            let segment = try parseSegment()
            segments.append(segment)
        }

        return JSONPathQuery(source: source, segments: segments)
    }

    // MARK: Segment parsing

    mutating func parseSegment() throws -> JSONPathQuery.Segment {
        if pos + 1 < chars.count && chars[pos] == "." && chars[pos + 1] == "." {
            pos += 2
            let selectors = try parseDescendantSelector()
            return JSONPathQuery.Segment(kind: .descendant, selectors: selectors)
        } else if pos < chars.count && chars[pos] == "." {
            pos += 1
            let selector = try parseDotSelector()
            return JSONPathQuery.Segment(kind: .child, selectors: [selector])
        } else if pos < chars.count && chars[pos] == "[" {
            let selectors = try parseBracketedSelection()
            return JSONPathQuery.Segment(kind: .child, selectors: selectors)
        } else {
            throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
    }

    mutating func parseDotSelector() throws -> JSONPathQuery.Selector {
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
        }
        if chars[pos] == "*" {
            pos += 1
            return .wildcard
        }
        let name = try parseMemberName()
        return .name(name)
    }

    mutating func parseDescendantSelector() throws -> [JSONPathQuery.Selector] {
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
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

    mutating func parseBracketedSelection() throws -> [JSONPathQuery.Selector] {
        try enterNesting()
        defer { depth -= 1 }
        guard pos < chars.count && chars[pos] == "[" else {
            throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
        pos += 1

        var selectors: [JSONPathQuery.Selector] = []
        skipWhitespace()

        if pos < chars.count && chars[pos] == "]" {
            throw JSONPathError.unexpected(position: pos, got: "]")
        }

        while true {
            let selector = try parseSelector()
            selectors.append(selector)
            skipWhitespace()
            guard pos < chars.count else {
                throw JSONPathError.unexpected(position: pos, got: "end of input")
            }
            if chars[pos] == "," {
                pos += 1
                skipWhitespace()
            } else if chars[pos] == "]" {
                pos += 1
                break
            } else {
                throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
            }
        }

        return selectors
    }

    mutating func parseSelector() throws -> JSONPathQuery.Selector {
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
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
        case "-", ":":
            return try parseIndexOrSlice()
        default:
            if chars[pos].isASCIIDigit {
                return try parseIndexOrSlice()
            }
            throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    /// Parses `start:end:step`, with every part optional, or a single index.
    mutating func parseIndexOrSlice() throws -> JSONPathQuery.Selector {
        let start = try parseOptionalInteger()
        skipWhitespace()
        guard pos < chars.count, chars[pos] == ":" else {
            guard let start else {
                throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
            }
            return .index(start)
        }
        pos += 1
        skipWhitespace()
        let end = try parseOptionalInteger()
        skipWhitespace()
        guard pos < chars.count, chars[pos] == ":" else {
            return .slice(start: start, end: end, step: nil)
        }
        pos += 1
        skipWhitespace()
        return .slice(start: start, end: end, step: try parseOptionalInteger())
    }

    /// Parses an integer of an index or slice, which has no leading zeros,
    /// is not `-0`, and is in the I-JSON range. Nil when none starts here.
    mutating func parseOptionalInteger() throws -> Int64? {
        let start = pos
        if pos < chars.count, chars[pos] == "-" { pos += 1 }
        let firstDigit = pos
        while pos < chars.count, chars[pos].isASCIIDigit { pos += 1 }
        guard pos > firstDigit else {
            if pos == start { return nil }
            throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
        if chars[firstDigit] == "0", pos - start > 1 {
            throw JSONPathError.invalidNumber(position: start)
        }
        guard let value = Int64(String(scalars: chars[start..<pos])), value >= ijsonMin, value <= ijsonMax else {
            throw JSONPathError.outOfRange(position: start)
        }
        return value
    }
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
