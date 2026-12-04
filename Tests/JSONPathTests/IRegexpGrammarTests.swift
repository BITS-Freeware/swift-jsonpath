import XCTest
@testable import JSONPath

/// RFC 9485 subset enforcement: patterns outside the grammar are invalid,
/// and an invalid pattern yields false from `match` and `search`.
final class IRegexpGrammarTests: XCTestCase {
    func testForbiddenConstructsAreInvalid() {
        let forbidden = [
            "\\d+", "\\w", "\\s", "\\b",            // shorthand classes and boundaries
            "(?=a)a", "(?!a)a", "(?:a)", "(?<n>a)", // lookaround, non-capturing and named groups
            "(a)\\1",                               // backreference
            "a*?", "a+?", "a??", "a*+",             // lazy and possessive quantifiers
            "(?i)A",                                // inline flags
            "\\Qa\\E",                              // quoting
            "a{2,}", "a{,2}", "a{3,2}", "a{x}",     // open or malformed ranges
            "a**", "*a", "+", "?a",                 // quantifier misuse
            "{", "}", "]", "a)", "(a", "(",         // unbalanced or stray delimiters
            "\\p{Foo}", "\\p{Cs}", "\\p{IsGreek}", "\\pL", // property names outside the grammar
            "[a", "[]", "[a-]b]", "[z-a]", "[a--]", "[[a]]", // malformed classes
            "\\x41", "\\u0041", "\\0", "\\/",       // escapes outside the grammar
            "a{99999}", "(a{1000}){1000}{1000}",    // too many repetitions
        ]
        for p in forbidden {
            XCTAssertFalse(IRegexp.isValid(p), "should be invalid: \(p)")
            XCTAssertFalse(IRegexp.fullMatch("a", pattern: p), "full: \(p)")
            XCTAssertFalse(IRegexp.search("a", pattern: p), "search: \(p)")
        }
    }

    func testPreviouslyAcceptedPatternsNoLongerMatch() {
        XCTAssertFalse(IRegexp.search("123", pattern: "\\d+"))
        XCTAssertFalse(IRegexp.search("aa", pattern: "(a)\\1"))
        XCTAssertFalse(IRegexp.search("a", pattern: "(?=a)a"))
        XCTAssertFalse(IRegexp.search("A", pattern: "(?i)a"))
        XCTAssertFalse(IRegexp.search("a", pattern: "\\Qa\\E"))
        XCTAssertFalse(IRegexp.search("aaa", pattern: "a*?"))
    }

    func testValidPatterns() {
        let valid = [
            "", "a", "a|b", "a||b", "()", "(a|b)*c", "a{3}", "a{2,5}", "[a-z0-9_-]",
            "[-a]", "[^-]", "[^a-c]", "[\\]\\[\\\\\\-]", "\\p{L}", "\\P{Nd}",
            "[\\p{Lu}\\p{Ll}]", "a.b", "\\(\\)\\*\\+\\?\\{\\}\\|\\.", "\u{1F600}+",
            "\\p{Cn}", "[a-]", "(a|(b|(c)))",
        ]
        for p in valid {
            XCTAssertTrue(IRegexp.isValid(p), "should be valid: \(p)")
        }
    }

    func testMatchingSemantics() {
        XCTAssertTrue(IRegexp.fullMatch("aaa", pattern: "a{2,3}"))
        XCTAssertFalse(IRegexp.fullMatch("a", pattern: "a{2,3}"))
        XCTAssertFalse(IRegexp.fullMatch("aaaa", pattern: "a{2,3}"))
        XCTAssertTrue(IRegexp.fullMatch("abab", pattern: "(ab)+"))
        XCTAssertTrue(IRegexp.fullMatch("", pattern: "(a*)*"))
        XCTAssertTrue(IRegexp.fullMatch("-", pattern: "[a-]"))
        XCTAssertTrue(IRegexp.fullMatch("5", pattern: "[0-9]"))
        XCTAssertFalse(IRegexp.fullMatch("a", pattern: "[^a-c]"))
        XCTAssertTrue(IRegexp.fullMatch("d", pattern: "[^a-c]"))
        XCTAssertTrue(IRegexp.search("xx5xx", pattern: "\\p{Nd}"))
        XCTAssertTrue(IRegexp.fullMatch("a\u{1F600}b", pattern: "a.b"))
        // `&&`, `#` and `{` characters carry no special meaning inside classes.
        XCTAssertTrue(IRegexp.fullMatch("&", pattern: "[&&]"))
        XCTAssertFalse(IRegexp.fullMatch("A", pattern: "a"))
    }
}
