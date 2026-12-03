import XCTest
@testable import JSONPath

/// Unit tests for the I-Regexp (RFC 9485) translator, covering each
/// construct the compliance suite exercises. `fullMatch` is anchored at
/// both ends; `search` is unanchored.
final class IRegexpTests: XCTestCase {
    // MARK: - Dot matcher

    func testDotMatchesAnyCharButCRAndLF() {
        XCTAssertTrue(IRegexp.fullMatch("abc", pattern: "a.c"))
        XCTAssertFalse(IRegexp.fullMatch("a\nc", pattern: "a.c"))
        XCTAssertFalse(IRegexp.fullMatch("a\rc", pattern: "a.c"))
        // `.` matches \u2028 and \u2029 (only CR and LF are excluded).
        XCTAssertTrue(IRegexp.fullMatch("a\u{2028}c", pattern: "a.c"))
        XCTAssertTrue(IRegexp.fullMatch("a\u{2029}c", pattern: "a.c"))
    }

    func testDotInCharacterClassIsLiteral() {
        // Inside a class `.` is a literal dot, so `a[.b]c` matches `abc`
        // and `a.c` but not `axc`.
        XCTAssertTrue(IRegexp.fullMatch("abc", pattern: "a[.b]c"))
        XCTAssertTrue(IRegexp.fullMatch("a.c", pattern: "a[.b]c"))
        XCTAssertFalse(IRegexp.fullMatch("axc", pattern: "a[.b]c"))
    }

    // MARK: - Escapes

    func testEscapedDotMatchesLiteralDot() {
        XCTAssertTrue(IRegexp.fullMatch("a.c", pattern: "a\\.c"))
        XCTAssertFalse(IRegexp.fullMatch("abc", pattern: "a\\.c"))
    }

    func testEscapedBackslashBeforeDot() {
        // `\\.` = a literal backslash followed by any non-CR/LF char.
        XCTAssertTrue(IRegexp.fullMatch("a\\bc", pattern: "a\\\\.c"))
        XCTAssertTrue(IRegexp.fullMatch("a\\\u{2028}c", pattern: "a\\\\.c"))
        XCTAssertFalse(IRegexp.fullMatch("abc", pattern: "a\\\\.c"))
    }

    func testEscapedBracketsAreLiteral() {
        XCTAssertTrue(IRegexp.fullMatch("a[b]c", pattern: "a\\[b\\]c"))
        XCTAssertFalse(IRegexp.fullMatch("abc", pattern: "a\\[b\\]c"))
    }

    func testSingleCharEscapesInClass() {
        // `[\n\r\t\-\^]` matches the five literal characters.
        let pattern = "[\\n\\r\\t\\-\\^]"
        for ch in ["\n", "\r", "\t", "-", "^"] {
            XCTAssertTrue(IRegexp.fullMatch(ch, pattern: pattern), "should match \(ch)")
        }
        for ch in ["n", "r", "t", "\\", "x"] {
            XCTAssertFalse(IRegexp.fullMatch(ch, pattern: pattern), "should not match \(ch)")
        }
    }

    // MARK: - Anchors and alternation

    func testExplicitCaretAndDollar() {
        XCTAssertTrue(IRegexp.fullMatch("abc", pattern: "^abc$"))
        XCTAssertFalse(IRegexp.fullMatch("abcx", pattern: ".*bc$"))
        XCTAssertTrue(IRegexp.fullMatch("abc", pattern: ".*bc$"))
    }

    func testAlternationAnchored() {
        // `match` anchors at both ends, so `ab|cd` matches `ab` and `cd`
        // but not `abcd`, `xcd` or `abx`.
        XCTAssertTrue(IRegexp.fullMatch("ab", pattern: "ab|cd"))
        XCTAssertTrue(IRegexp.fullMatch("cd", pattern: "ab|cd"))
        XCTAssertFalse(IRegexp.fullMatch("abcd", pattern: "ab|cd"))
        XCTAssertFalse(IRegexp.fullMatch("xcd", pattern: "ab|cd"))
        XCTAssertFalse(IRegexp.fullMatch("abx", pattern: "ab|cd"))
    }

    // MARK: - Literals

    func testDoubleQuotesInPattern() {
        XCTAssertTrue(IRegexp.fullMatch("a\"b", pattern: "a\"b"))
    }

    // MARK: - Unicode classes

    func testUnicodeCharClass() {
        // \p{Lu} = uppercase letters; \P{Lu} = its negation.
        XCTAssertTrue(IRegexp.fullMatch("\u{0416}", pattern: "\\p{Lu}"))
        XCTAssertFalse(IRegexp.fullMatch("\u{0436}", pattern: "\\p{Lu}"))
        XCTAssertTrue(IRegexp.fullMatch("\u{0436}", pattern: "\\P{Lu}"))
        XCTAssertTrue(IRegexp.fullMatch("1", pattern: "\\P{Lu}"))
    }

    func testSurrogatePair() {
        // `.` matches a single character, including a surrogate pair.
        XCTAssertTrue(IRegexp.fullMatch("a\u{10001}b", pattern: "a.b"))
    }

    // MARK: - Anchored vs unanchored

    func testFullMatchIsAnchored() {
        XCTAssertTrue(IRegexp.fullMatch("ab", pattern: "ab"))
        XCTAssertFalse(IRegexp.fullMatch("xab", pattern: "ab"))
        XCTAssertFalse(IRegexp.fullMatch("abx", pattern: "ab"))
        // A trailing newline is not matched by the anchor.
        XCTAssertFalse(IRegexp.fullMatch("ab\n", pattern: "ab"))
    }

    func testSearchIsUnanchored() {
        XCTAssertTrue(IRegexp.search("xab", pattern: "ab"))
        XCTAssertTrue(IRegexp.search("abx", pattern: "ab"))
        XCTAssertTrue(IRegexp.search("ab\n", pattern: "ab"))
        XCTAssertFalse(IRegexp.search("abc", pattern: "z"))
    }

    // MARK: - Invalid patterns

    func testInvalidPatternYieldsNoMatch() {
        // Unbalanced character class.
        XCTAssertFalse(IRegexp.fullMatch("a", pattern: "[abc"))
        XCTAssertFalse(IRegexp.search("a", pattern: "[abc"))
        // Trailing backslash.
        XCTAssertFalse(IRegexp.fullMatch("a", pattern: "a\\"))
        // \p without a closed brace.
        XCTAssertFalse(IRegexp.fullMatch("a", pattern: "\\p{Lu"))
        // An invalid pattern is not an error: it just does not match.
        XCTAssertFalse(IRegexp.search("a", pattern: "["))
    }

    func testIsValid() {
        XCTAssertTrue(IRegexp.isValid("abc"))
        XCTAssertTrue(IRegexp.isValid("a.c"))
        XCTAssertTrue(IRegexp.isValid("\\p{Lu}"))
        XCTAssertTrue(IRegexp.isValid("[a-z]"))
        XCTAssertFalse(IRegexp.isValid("[abc"))
        XCTAssertFalse(IRegexp.isValid("a\\"))
        XCTAssertFalse(IRegexp.isValid("\\p{Lu"))
    }
}
