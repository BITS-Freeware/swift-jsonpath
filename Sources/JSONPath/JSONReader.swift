// A strict JSON reader (RFC 8259) over `String` and `Data`.
//
// - Objects keep their member order.
// - Duplicate member names are rejected, and so are lone surrogate escapes.
//   Both are I-JSON (RFC 7493) rules that are stricter than RFC 8259, which
//   allows them; see the `JSONReader` documentation.
// - Nesting deeper than `maxDepth` (default 512) throws `.nestingTooDeep`
//   instead of exhausting the stack.
// - Numbers keep every digit (see `JSONNumber`).
// - Errors carry the line, column, and byte offset of the problem.

import Foundation

/// Reads JSON text into a `JSONValue`.
///
/// The reader follows RFC 8259 with the I-JSON (RFC 7493) restrictions that
/// matter for JSONPath: duplicate member names and unpaired surrogate
/// escapes (`"\ud800"`) are rejected, which RFC 8259 itself would allow.
/// Numbers keep every digit; one beyond the range of `Double` is an error.
public struct JSONReader: Sendable {
    /// The default limit on array/object nesting.
    public static let defaultMaxDepth = 512

    /// The deepest array/object nesting the reader accepts.
    public let maxDepth: Int

    /// A reader with the default nesting limit.
    public init() {
        self.maxDepth = JSONReader.defaultMaxDepth
    }

    /// - Parameter maxDepth: nesting limit; deeper input throws
    ///   `JSONError.Kind.nestingTooDeep`.
    public init(maxDepth: Int) {
        self.maxDepth = maxDepth
    }

    public func parse(_ source: String) throws -> JSONValue {
        try parse(Array(source.utf8))
    }

    public func parse(_ source: Data) throws -> JSONValue {
        try parse(Array(source))
    }

    private func parse(_ bytes: [UInt8]) throws -> JSONValue {
        var p = Parser(bytes: bytes, maxDepth: maxDepth)
        let value = try p.parseValue()
        p.skipWhitespace()
        guard p.atEnd else {
            throw p.error(.trailingContent)
        }
        return value
    }
}

private struct Parser {
    let bytes: [UInt8]
    var index = 0
    var line = 1
    var column = 1

    let maxDepth: Int
    var depth = 0

    init(bytes: [UInt8], maxDepth: Int) {
        self.bytes = bytes
        self.maxDepth = maxDepth
    }

    /// Enters an array or object, throwing when it would exceed the limit.
    mutating func enterContainer() throws {
        depth += 1
        if depth > maxDepth { throw error(.nestingTooDeep) }
    }

    var atEnd: Bool { index >= bytes.count }

    func error(_ kind: JSONError.Kind) -> JSONError {
        JSONError(kind, line: line, column: column, byteOffset: index)
    }
    @discardableResult
    mutating func advance() -> UInt8 {
        let b = bytes[index]
        index += 1
        if b == 0x0A {
            line += 1
            column = 1
        } else {
            column += 1
        }
        return b
    }

    mutating func skipWhitespace() {
        while !atEnd {
            let b = bytes[index]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                advance()
            } else {
                break
            }
        }
    }

    mutating func parseValue() throws -> JSONValue {
        skipWhitespace()
        guard !atEnd else { throw error(.unexpectedEnd) }
        switch bytes[index] {
        case 0x7B: // {
            return try parseObject()
        case 0x5B: // [
            return try parseArray()
        case 0x22: // "
            return .string(try parseString())
        case 0x74: // t
            return try parseLiteral("true", .bool(true))
        case 0x66: // f
            return try parseLiteral("false", .bool(false))
        case 0x6E: // n
            return try parseLiteral("null", .null)
        case 0x2D, 0x30...0x39: // - or digit
            return try parseNumber()
        default:
            throw error(.unexpectedCharacter)
        }
    }

    mutating func parseLiteral(_ literal: String, _ value: JSONValue) throws -> JSONValue {
        let start = index
        var length = 0
        for expected in literal.utf8 {
            guard start + length < bytes.count, bytes[start + length] == expected else {
                throw error(.unexpectedCharacter)
            }
            length += 1
        }
        index += length
        column += length
        return value
    }

    mutating func parseObject() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        advance() // {
        var members: [(String, JSONValue)] = []
        // The names so far, once there are more than a few.
        var names: Set<ScalarKey> = []
        skipWhitespace()
        if !atEnd, bytes[index] == 0x7D {
            advance()
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard !atEnd, bytes[index] == 0x22 else {
                throw error(.unexpectedCharacter)
            }
            let key = try parseString()
            let isRepeated: Bool
            if members.count < 8 {
                isRepeated = members.contains { $0.0.hasSameScalars(as: key) }
            } else {
                if names.isEmpty { names = Set(members.map { ScalarKey($0.0) }) }
                isRepeated = !names.insert(ScalarKey(key)).inserted
            }
            if isRepeated { throw error(.duplicateMemberName) }
            skipWhitespace()
            guard !atEnd, bytes[index] == 0x3A else { // :
                throw error(.unexpectedCharacter)
            }
            advance()
            let value = try parseValue()
            members.append((key, value))
            skipWhitespace()
            guard !atEnd else { throw error(.unexpectedEnd) }
            if bytes[index] == 0x2C { // ,
                advance()
            } else if bytes[index] == 0x7D { // }
                advance()
                return .object(members)
            } else {
                throw error(.unexpectedCharacter)
            }
        }
    }

    mutating func parseArray() throws -> JSONValue {
        try enterContainer()
        defer { depth -= 1 }
        advance() // [
        var items: [JSONValue] = []
        skipWhitespace()
        if !atEnd, bytes[index] == 0x5D {
            advance()
            return .array(items)
        }
        while true {
            let value = try parseValue()
            items.append(value)
            skipWhitespace()
            guard !atEnd else { throw error(.unexpectedEnd) }
            if bytes[index] == 0x2C { // ,
                advance()
            } else if bytes[index] == 0x5D { // ]
                advance()
                return .array(items)
            } else {
                throw error(.unexpectedCharacter)
            }
        }
    }

    mutating func parseString() throws -> String {
        advance() // opening quote
        var text: [UInt8] = []
        while true {
            // Copy up to the next quote, escape, or error in one go. A
            // string has no line breaks, so only the column moves.
            let start = index
            while !atEnd, bytes[index] != 0x22, bytes[index] != 0x5C, bytes[index] >= 0x20 {
                let length = bytes[index] < 0x80 ? 1 : try utf8SequenceLength(at: index)
                index += length
                column += length
            }
            guard !atEnd else { throw error(.unexpectedEnd) }
            switch bytes[index] {
            case 0x22: // "
                defer { advance() }
                if text.isEmpty { return String(decoding: bytes[start..<index], as: UTF8.self) }
                text += bytes[start..<index]
                return String(decoding: text, as: UTF8.self)
            case 0x5C: // \
                text += bytes[start..<index]
                advance()
                text += UTF8.encode(try parseEscape())!
            default:
                throw error(.unescapedControlCharacter)
            }
        }
    }

    /// Reads an escape after its backslash.
    private mutating func parseEscape() throws -> Unicode.Scalar {
        guard !atEnd else { throw error(.unexpectedEnd) }
        switch advance() {
        case 0x22: return "\""
        case 0x5C: return "\\"
        case 0x2F: return "/"
        case 0x62: return "\u{08}"
        case 0x66: return "\u{0C}"
        case 0x6E: return "\n"
        case 0x72: return "\r"
        case 0x74: return "\t"
        case 0x75: // u
            let unit = UInt32(try parseHex4())
            if let scalar = Unicode.Scalar(unit) { return scalar }
            // A high surrogate must be followed by a low one, which cannot
            // stand on its own.
            guard unit <= 0xDBFF, index + 1 < bytes.count, bytes[index] == 0x5C, bytes[index + 1] == 0x75 else {
                throw error(.invalidEscape)
            }
            advance() // \
            advance() // u
            let low = UInt32(try parseHex4())
            guard (0xDC00...0xDFFF).contains(low),
                  let scalar = Unicode.Scalar(0x10000 + ((unit - 0xD800) << 10 | (low - 0xDC00))) else {
                throw error(.invalidEscape)
            }
            return scalar
        default:
            throw error(.invalidEscape)
        }
    }

    private mutating func parseHex4() throws -> UInt16 {
        var value: UInt16 = 0
        for _ in 0..<4 {
            guard !atEnd else { throw error(.unexpectedEnd) }
            let b = advance()
            let digit: UInt16
            switch b {
            case 0x30...0x39: digit = UInt16(b - 0x30)
            case 0x41...0x46: digit = UInt16(b - 0x41 + 10)
            case 0x61...0x66: digit = UInt16(b - 0x61 + 10)
            default: throw error(.invalidEscape)
            }
            value = value &* 16 &+ digit
        }
        return value
    }

    /// The length of the valid multi-byte UTF-8 sequence at `start`.
    private func utf8SequenceLength(at start: Int) throws -> Int {
        let b0 = bytes[start]
        let length: Int
        let min: UInt32
        if b0 & 0xE0 == 0xC0 { length = 2; min = 0x0080 }
        else if b0 & 0xF0 == 0xE0 { length = 3; min = 0x0800 }
        else if b0 & 0xF8 == 0xF0 { length = 4; min = 0x10000 }
        else { throw error(.invalidUTF8) }
        guard start + length <= bytes.count else { throw error(.invalidUTF8) }
        var code: UInt32 = UInt32(b0 & (0xFF >> (length + 1)))
        for i in 1..<length {
            let b = bytes[start + i]
            guard b & 0xC0 == 0x80 else { throw error(.invalidUTF8) }
            code = (code << 6) | UInt32(b & 0x3F)
        }
        guard code >= min, code <= 0x10FFFF,
              !(code >= 0xD800 && code <= 0xDFFF)
        else { throw error(.invalidUTF8) }
        return length
    }

    mutating func parseNumber() throws -> JSONValue {
        let start = index
        if !atEnd, bytes[index] == 0x2D { // -
            advance()
        }
        // Integer part.
        guard !atEnd else { throw error(.invalidNumber) }
        if bytes[index] == 0x30 { // 0
            advance()
            // No leading zeros.
            if !atEnd, (0x30...0x39).contains(bytes[index]) {
                throw error(.invalidNumber)
            }
        } else {
            guard (0x31...0x39).contains(bytes[index]) else {
                throw error(.invalidNumber)
            }
            while !atEnd, (0x30...0x39).contains(bytes[index]) {
                advance()
            }
        }
        if !atEnd, bytes[index] == 0x2E { // .
            advance()
            guard !atEnd, (0x30...0x39).contains(bytes[index]) else {
                throw error(.invalidNumber)
            }
            while !atEnd, (0x30...0x39).contains(bytes[index]) {
                advance()
            }
        }
        if !atEnd, bytes[index] == 0x65 || bytes[index] == 0x45 { // e E
            advance()
            if !atEnd, bytes[index] == 0x2B || bytes[index] == 0x2D {
                advance()
            }
            guard !atEnd, (0x30...0x39).contains(bytes[index]) else {
                throw error(.invalidNumber)
            }
            while !atEnd, (0x30...0x39).contains(bytes[index]) {
                advance()
            }
        }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        guard let number = JSONNumber(jsonText: text), number.doubleValue.isFinite else {
            throw error(.invalidNumber)
        }
        return .number(number)
    }
}
