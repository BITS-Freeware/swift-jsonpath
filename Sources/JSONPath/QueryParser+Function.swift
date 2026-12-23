import Foundation

extension QueryParser {
    mutating func parseFunctionExpr() throws -> JSONPathQuery.FunctionCall {
        try enterNesting()
        defer { depth -= 1 }
        var name = ""
        let nameStart = pos
        while pos < chars.count && isFunctionNameChar(chars[pos]) {
            name.unicodeScalars.append(chars[pos])
            pos += 1
        }
        guard pos > nameStart && isFunctionNameStart(chars[nameStart]) else {
            throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }

        guard pos < chars.count && chars[pos] == "(" else {
            throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
        pos += 1

        var arguments: [JSONPathQuery.FunctionArgument] = []
        skipWhitespace()
        if pos < chars.count && chars[pos] != ")" {
            while true {
                let arg = try parseFunctionArgument()
                arguments.append(arg)
                skipWhitespace()
                guard pos < chars.count else {
                    throw JSONPathError.unexpected(position: pos, got: "end of input")
                }
                if chars[pos] == "," {
                    pos += 1
                    skipWhitespace()
                } else if chars[pos] == ")" {
                    break
                } else {
                    throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
                }
            }
        }
        guard pos < chars.count && chars[pos] == ")" else {
            throw JSONPathError.unexpected(position: pos, got: pos < chars.count ? String(chars[pos]) : "end of input")
        }
        pos += 1

        return JSONPathQuery.FunctionCall(name: name, arguments: arguments)
    }

    mutating func parseFunctionArgument() throws -> JSONPathQuery.FunctionArgument {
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
            let expr = try parseLogicalOr()
            return .logical(expr)
        case "-":
            let num = try parseNumberLiteral()
            return .literal(num)
        default:
            if chars[pos].isASCIIDigit {
                let num = try parseNumberLiteral()
                return .literal(num)
            }
            if isFunctionNameStart(chars[pos]) {
                let funcCall = try parseFunctionExpr()
                return .function(funcCall)
            }
            throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
        }
    }

    // MARK: Literals

    mutating func parseStringLiteral() throws -> String {
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
        }
        let quote = chars[pos]
        pos += 1
        var result = ""

        while pos < chars.count {
            let c = chars[pos]
            if c == quote {
                pos += 1
                return result
            }
            if c == "\\" {
                pos += 1
                guard pos < chars.count else {
                    throw JSONPathError.unterminatedString(position: pos)
                }
                let esc = chars[pos]
                switch esc {
                case "b": result.append("\u{0008}"); pos += 1
                case "f": result.append("\u{000C}"); pos += 1
                case "n": result.append("\n"); pos += 1
                case "r": result.append("\r"); pos += 1
                case "t": result.append("\t"); pos += 1
                case "/": result.append("/"); pos += 1
                case "\\": result.append("\\"); pos += 1
                case "\"":
                    // Only a double-quoted string may escape `"`.
                    guard quote == "\"" else {
                        throw JSONPathError.invalidEscape(position: pos)
                    }
                    result.append("\""); pos += 1
                case "'":
                    // Only a single-quoted string may escape `'`.
                    guard quote == "'" else {
                        throw JSONPathError.invalidEscape(position: pos)
                    }
                    result.append("'"); pos += 1
                case "u":
                    pos += 1
                    guard pos + 4 <= chars.count else {
                        throw JSONPathError.invalidUnicodeEscape(position: pos)
                    }
                    guard chars[pos..<pos+4].allSatisfy({ $0.isASCIIHexDigit }) else {
                        throw JSONPathError.invalidUnicodeEscape(position: pos)
                    }
                    let hex = String(scalars: chars[pos..<pos+4])
                    guard let code = UInt32(hex, radix: 16) else {
                        throw JSONPathError.invalidUnicodeEscape(position: pos)
                    }
                    pos += 4
                    if (0xD800...0xDBFF).contains(code) {
                        guard pos + 6 <= chars.count && chars[pos] == "\\" && chars[pos+1] == "u" else {
                            throw JSONPathError.invalidUnicodeEscape(position: pos)
                        }
                        pos += 2
                        guard chars[pos..<pos+4].allSatisfy({ $0.isASCIIHexDigit }) else {
                            throw JSONPathError.invalidUnicodeEscape(position: pos)
                        }
                        let hex2 = String(scalars: chars[pos..<pos+4])
                        guard let code2 = UInt32(hex2, radix: 16) else {
                            throw JSONPathError.invalidUnicodeEscape(position: pos)
                        }
                        pos += 4
                        guard (0xDC00...0xDFFF).contains(code2) else {
                            throw JSONPathError.invalidUnicodeEscape(position: pos)
                        }
                        let combined = 0x10000 + ((code - 0xD800) << 10) + (code2 - 0xDC00)
                        guard let scalar = Unicode.Scalar(combined) else {
                            throw JSONPathError.invalidUnicodeEscape(position: pos)
                        }
                        result.append(Character(scalar))
                    } else if (0xDC00...0xDFFF).contains(code) {
                        throw JSONPathError.invalidUnicodeEscape(position: pos)
                    } else {
                        guard let scalar = Unicode.Scalar(code) else {
                            throw JSONPathError.invalidUnicodeEscape(position: pos)
                        }
                        result.append(Character(scalar))
                    }
                default:
                    throw JSONPathError.invalidEscape(position: pos)
                }
            } else {
                if c.value < 0x20 {
                    throw JSONPathError.unexpected(position: pos, got: String(c))
                }
                result.unicodeScalars.append(c)
                pos += 1
            }
        }
        throw JSONPathError.unterminatedString(position: pos)
    }

    mutating func parseNumberLiteral() throws -> JSONPathQuery.Literal {
        let start = pos
        var isNegative = false

        if pos < chars.count && chars[pos] == "-" {
            pos += 1
            isNegative = true
        }

        if pos >= chars.count || !chars[pos].isASCIIDigit {
            throw JSONPathError.invalidNumber(position: start)
        }

        var intPart = ""
        if chars[pos] == "0" {
            if pos + 1 < chars.count && chars[pos + 1].isASCIIDigit {
                throw JSONPathError.invalidNumber(position: start)
            }
            intPart = "0"
            pos += 1
        } else {
            while pos < chars.count && chars[pos].isASCIIDigit {
                intPart.unicodeScalars.append(chars[pos])
                pos += 1
            }
        }

        var hasFrac = false
        var fracPart = ""
        if pos < chars.count && chars[pos] == "." {
            hasFrac = true
            pos += 1
            if pos >= chars.count || !chars[pos].isASCIIDigit {
                throw JSONPathError.invalidNumber(position: start)
            }
            while pos < chars.count && chars[pos].isASCIIDigit {
                fracPart.unicodeScalars.append(chars[pos])
                pos += 1
            }
        }

        var hasExp = false
        var expPart = ""
        var expNegative = false
        if pos < chars.count && (chars[pos] == "e" || chars[pos] == "E") {
            hasExp = true
            pos += 1
            if pos < chars.count && (chars[pos] == "+" || chars[pos] == "-") {
                if chars[pos] == "-" { expNegative = true }
                pos += 1
            }
            if pos >= chars.count || !chars[pos].isASCIIDigit {
                throw JSONPathError.invalidNumber(position: start)
            }
            while pos < chars.count && chars[pos].isASCIIDigit {
                expPart.unicodeScalars.append(chars[pos])
                pos += 1
            }
        }

        let text = (isNegative ? "-" : "") + intPart + (hasFrac ? "." + fracPart : "") + (hasExp ? "e" + (expNegative ? "-" : "") + expPart : "")
        guard let number = JSONNumber(jsonText: text) else {
            throw JSONPathError.invalidNumber(position: start)
        }
        return .number(number)
    }

    // MARK: Member name

    mutating func parseMemberName() throws -> String {
        guard pos < chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
        }
        let first = chars[pos]
        // A member name starts with a letter, underscore, or a non-ASCII
        // character (e.g. ☺, 😀). It does not start with a digit or ASCII
        // punctuation (e.g. `$.1`, `$.&` are invalid).
        if !(first.isASCIILetter || first == "_" || isNonAscii(first)) {
            throw JSONPathError.unexpected(position: pos, got: String(first))
        }
        var name = String(first)
        pos += 1
        while pos < chars.count {
            let c = chars[pos]
            if c.isASCIILetter || c == "_" || c.isASCIIDigit || isNonAscii(c) {
                name.unicodeScalars.append(c)
                pos += 1
            } else {
                break
            }
        }
        return name
    }

    /// True for characters outside the basic ASCII range. These are allowed
    /// in member names (the conformance suite uses ☺ and 😀).
    func isNonAscii(_ c: Unicode.Scalar) -> Bool {
        c.value > 127
    }

    // MARK: Keywords

    mutating func matchKeyword(_ keyword: String) throws {
        let k = Array(keyword.unicodeScalars)
        guard pos + k.count <= chars.count else {
            throw JSONPathError.unexpected(position: pos, got: "end of input")
        }
        for (i, c) in k.enumerated() {
            if chars[pos + i] != c {
                throw JSONPathError.unexpected(position: pos, got: String(chars[pos]))
            }
        }
        pos += k.count
    }

    // MARK: Function name helpers

    func isFunctionNameStart(_ c: Unicode.Scalar) -> Bool {
        c.isLowercaseASCII
    }

    func isFunctionNameChar(_ c: Unicode.Scalar) -> Bool {
        c.isLowercaseASCII || c.isASCIIDigit || c == "_"
    }

    // MARK: Whitespace

    mutating func skipWhitespace() {
        while pos < chars.count {
            let c = chars[pos]
            if c == " " || c == "\t" || c == "\n" || c == "\r" {
                pos += 1
            } else {
                break
            }
        }
    }
}
