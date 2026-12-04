// A strict JSON reader (RFC 8259) over `String` and `Data`.
//
// - Objects keep their member order.
// - Duplicate member names are rejected, and so are lone surrogate escapes.
//   Both are I-JSON (RFC 7493) rules that are stricter than RFC 8259, which
//   allows them; see the `JSONReader` documentation.
// - Nesting deeper than `maxDepth` (default 512) throws `.nestingTooDeep`
//   instead of exhausting the stack.
// - Integers in the I-JSON range (RFC 7493) are stored exactly as
//   `Int64`; every other number is `Double`.
// - Errors carry the line, column and byte offset of the problem.

import Foundation

/// Reads JSON text into a `Value`.
///
/// The reader follows RFC 8259 with the I-JSON (RFC 7493) restrictions that
/// matter for JSONPath: duplicate member names and unpaired surrogate
/// escapes (`"\ud800"`) are rejected, which RFC 8259 itself would allow.
/// Numbers in the I-JSON integer range are kept exactly.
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

    public func parse(_ source: String) throws -> Value {
        try parse(Array(source.utf8))
    }

    public func parse(_ source: Data) throws -> Value {
        try parse(Array(source))
    }

    private func parse(_ bytes: [UInt8]) throws -> Value {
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
    /// Member names of each object on the parse stack, innermost last.
    /// Keys are UTF-8 bytes: names differ when their scalars differ,
    /// even if Swift would call the strings canonically equivalent.
    var objectKeyStack: [Set<[UInt8]>] = []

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

    mutating func parseValue() throws -> Value {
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

    mutating func parseLiteral(_ literal: String, _ value: Value) throws -> Value {
        let start = index
        for expected in literal.utf8 {
            guard !atEnd, bytes[index] == expected else {
                index = start
                throw error(.unexpectedCharacter)
            }
            advance()
        }
        return value
    }

    mutating func parseObject() throws -> Value {
        try enterContainer()
        defer { depth -= 1 }
        advance() // {
        var members: [(String, Value)] = []
        objectKeyStack.append(Set())
        defer { objectKeyStack.removeLast() }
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
            let keyBytes = Array(key.utf8)
            if objectKeyStack[objectKeyStack.count - 1].contains(keyBytes) {
                throw error(.duplicateMemberName)
            }
            objectKeyStack[objectKeyStack.count - 1].insert(keyBytes)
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

    mutating func parseArray() throws -> Value {
        try enterContainer()
        defer { depth -= 1 }
        advance() // [
        var items: [Value] = []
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
        var codePoints: [UInt32] = []
        while true {
            guard !atEnd else { throw error(.unexpectedEnd) }
            let b = bytes[index]
            if b == 0x22 { // "
                advance()
                return String(utf16CodeUnits: utf16(codePoints), count: utf16(codePoints).count)
            }
            if b == 0x5C { // \
                advance()
                guard !atEnd else { throw error(.unexpectedEnd) }
                let e = advance()
                switch e {
                case 0x22: codePoints.append(0x22)
                case 0x5C: codePoints.append(0x5C)
                case 0x2F: codePoints.append(0x2F)
                case 0x62: codePoints.append(0x08)
                case 0x66: codePoints.append(0x0C)
                case 0x6E: codePoints.append(0x0A)
                case 0x72: codePoints.append(0x0D)
                case 0x74: codePoints.append(0x09)
                case 0x75: // u
                    let unit = try parseHex4()
                    // A high surrogate must be followed by a low
                    // surrogate to form a valid code point.
                    if unit >= 0xD800 && unit <= 0xDBFF {
                        guard !atEnd, bytes[index] == 0x5C,
                              index + 1 < bytes.count, bytes[index + 1] == 0x75
                        else { throw error(.invalidEscape) }
                        advance() // \
                        advance() // u
                        let low = try parseHex4()
                        guard low >= 0xDC00 && low <= 0xDFFF else {
                            throw error(.invalidEscape)
                        }
                        let cp = 0x10000
                            + ((UInt32(unit - 0xD800) << 10) | UInt32(low - 0xDC00))
                        codePoints.append(cp)
                    } else {
                        codePoints.append(UInt32(unit))
                    }
                default:
                    throw error(.invalidEscape)
                }
                continue
            }
            if b < 0x20 {
                throw error(.unescapedControlCharacter)
            }
            let (cp, length) = try decodeUTF8CodePoint(at: index)
            codePoints.append(cp)
            for _ in 0..<length {
                if !atEnd && bytes[index] == 0x0A {
                    line += 1
                    column = 1
                } else {
                    column += 1
                }
                index += 1
            }
        }
    }

    private func utf16(_ codePoints: [UInt32]) -> [UInt16] {
        var units: [UInt16] = []
        for cp in codePoints {
            if cp <= 0xFFFF {
                units.append(UInt16(cp))
            } else {
                let v = cp - 0x10000
                units.append(UInt16(0xD800 + (v >> 10)))
                units.append(UInt16(0xDC00 + (v & 0x3FF)))
            }
        }
        return units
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

    /// Decodes one UTF-8 code point starting at `index` without
    /// advancing. Returns the code point and the sequence length.
    private func decodeUTF8CodePoint(at start: Int) throws -> (UInt32, Int) {
        let b0 = bytes[start]
        if b0 < 0x80 { return (UInt32(b0), 1) }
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
        return (code, length)
    }

    mutating func parseNumber() throws -> Value {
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
        var isDouble = false
        if !atEnd, bytes[index] == 0x2E { // .
            isDouble = true
            advance()
            guard !atEnd, (0x30...0x39).contains(bytes[index]) else {
                throw error(.invalidNumber)
            }
            while !atEnd, (0x30...0x39).contains(bytes[index]) {
                advance()
            }
        }
        if !atEnd, bytes[index] == 0x65 || bytes[index] == 0x45 { // e E
            isDouble = true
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
        if !isDouble, let i = Int64(text) {
            if i >= Self.ijsonMin, i <= Self.ijsonMax {
                return .number(Number(.int(i)))
            }
        }
        guard let d = Double(text), d.isFinite else {
            throw error(.invalidNumber)
        }
        return .number(Number(.double(d)))
    }

    /// I-JSON range (RFC 7493): -(2^53)+1 ... 2^53-1.
    static let ijsonMin = Int64(-(1 << 53)) + 1
    static let ijsonMax = Int64(1 << 53) - 1
}
