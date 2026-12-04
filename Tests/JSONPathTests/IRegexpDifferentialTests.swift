import Foundation
import XCTest
@testable import JSONPath

/// Compares the I-Regexp matcher with NSRegularExpression on random
/// patterns built only from constructs both read the same way once
/// translated: `.` becomes `[^\n\r]` (RFC 9485), `^`/`$` become `\A`/`\z`,
/// groups become non-capturing, and literals become `\x{..}` escapes.
final class IRegexpDifferentialTests: XCTestCase {
    /// Scalars for literals and subjects: line terminators, combining
    /// marks, astral and noncharacter code points, and regex syntax.
    static let alphabet: [UInt32] = [
        0x61, 0x62, 0x63, 0x41, 0xE9, 0x65, 0x301, 0x1F600, 0x0A, 0x0D, 0x2028, 0x85,
        0x2D, 0x5E, 0x24, 0x31, 0x663, 0x20, 0xA0, 0x2E, 0x5D, 0x10FFFF, 0xFEFF, 0x5C,
    ]
    static let categories = [
        "L", "Lu", "Ll", "Lo", "M", "Mn", "N", "Nd", "P", "Po", "Pd",
        "Z", "Zs", "Zl", "S", "So", "C", "Cc", "Cf", "Co", "Cn",
    ]

    /// Builds a pattern as (I-Regexp, ICU) text pairs.
    struct Generator {
        var rng: SplitMix64

        mutating func scalar() -> UInt32 { alphabet[rng.below(alphabet.count)] }

        static func icu(_ v: UInt32) -> String { "\\x{" + String(v, radix: 16) + "}" }

        mutating func literal() -> (String, String) {
            let v = scalar()
            let icu = Self.icu(v)
            switch v {
            case 0x0A: return (rng.below(2) == 0 ? "\\n" : "\n", icu)
            case 0x0D: return (rng.below(2) == 0 ? "\\r" : "\r", icu)
            case 0x24: return ("[$]", icu)
            case 0x2E, 0x5C, 0x5D, 0x5E: return ("\\" + String(Unicode.Scalar(v)!), icu)
            default: return (String(Unicode.Scalar(v)!), icu)
            }
        }

        mutating func classMember() -> (String, String, UInt32) {
            let v = scalar()
            switch v {
            case 0x2D, 0x5C, 0x5D, 0x5E: return ("\\" + String(Unicode.Scalar(v)!), Self.icu(v), v)
            case 0x0A: return ("\\n", Self.icu(v), v)
            default: return (String(Unicode.Scalar(v)!), Self.icu(v), v)
            }
        }

        mutating func characterClass() -> (String, String) {
            var irx = "[", icu = "["
            if rng.below(3) == 0 { irx += "^"; icu += "^" }
            for _ in 0...rng.below(3) {
                if rng.below(4) == 0 {
                    let c = categories[rng.below(categories.count)]
                    irx += "\\p{\(c)}"; icu += "\\p{\(c)}"
                    continue
                }
                let a = classMember()
                if rng.below(3) == 0 {
                    let b = classMember()
                    if a.2 <= b.2 {
                        irx += a.0 + "-" + b.0; icu += a.1 + "-" + b.1
                        continue
                    }
                }
                irx += a.0; icu += a.1
            }
            if rng.below(5) == 0 { irx += "-"; icu += "\\-" }
            return (irx + "]", icu + "]")
        }

        mutating func atom(_ depth: Int) -> (String, String) {
            switch rng.below(depth > 2 ? 6 : 8) {
            case 0, 1: return literal()
            case 2: return (".", "[^\\n\\r]")
            case 3:
                let c = categories[rng.below(categories.count)]
                let p = rng.below(4) == 0 ? "\\P" : "\\p"
                return (p + "{\(c)}", p + "{\(c)}")
            case 4: return characterClass()
            case 5: return rng.below(2) == 0 ? ("^", "(?:\\A)") : ("$", "(?:\\z)")
            default:
                let (a, b) = alternation(depth + 1)
                return ("(" + a + ")", "(?:" + b + ")")
            }
        }

        mutating func piece(_ depth: Int) -> (String, String) {
            let (a, b) = atom(depth)
            let n = rng.below(3), m = n + rng.below(3)
            let q: String
            switch rng.below(10) {
            case 0: q = "*"
            case 1: q = "+"
            case 2: q = "?"
            case 3: q = "{\(n)}"
            case 4: q = "{\(n),\(m)}"
            case 5: q = "{\(n),}"
            default: q = ""
            }
            return (a + q, b + q)
        }

        mutating func branch(_ depth: Int) -> (String, String) {
            var x = "", y = ""
            for _ in 0..<rng.below(4) {
                let (a, b) = piece(depth)
                x += a; y += b
            }
            return (x, y)
        }

        mutating func alternation(_ depth: Int) -> (String, String) {
            var (x, y) = branch(depth)
            while rng.below(4) == 0 {
                let (a, b) = branch(depth)
                x += "|" + a; y += "|" + b
            }
            return (x, y)
        }

        mutating func subject() -> String {
            var s = String.UnicodeScalarView()
            for _ in 0..<rng.below(7) { s.append(Unicode.Scalar(scalar())!) }
            return String(s)
        }
    }

    func testAgreesWithNSRegularExpression() throws {
        var gen = Generator(rng: SplitMix64(seed: 9485))
        var compared = 0
        for _ in 0..<200 {
            let (irx, icu) = gen.alternation(0)
            XCTAssertTrue(IRegexp.isValid(irx), irx.debugDescription)
            let full = try NSRegularExpression(pattern: "\\A(?:" + icu + ")\\z")
            let part = try NSRegularExpression(pattern: "(?:" + icu + ")")
            for _ in 0..<6 {
                let s = gen.subject()
                let range = NSRange(location: 0, length: s.utf16.count)
                XCTAssertEqual(
                    IRegexp.fullMatch(s, pattern: irx), full.firstMatch(in: s, range: range) != nil,
                    "match \(irx.debugDescription) on \(s.debugDescription)"
                )
                XCTAssertEqual(
                    IRegexp.search(s, pattern: irx), part.firstMatch(in: s, range: range) != nil,
                    "search \(irx.debugDescription) on \(s.debugDescription)"
                )
                compared += 1
            }
        }
        XCTAssertEqual(compared, 1200)
    }
}
