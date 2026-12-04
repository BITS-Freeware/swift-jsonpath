import XCTest
@testable import JSONPath

/// Regression tests for inputs that used to crash the process or run
/// for effectively unbounded time. Inputs are kept just over the
/// limits so the tests stay fast in debug builds.
final class HostileInputTests: XCTestCase {
    // MARK: JSON reader depth

    func testDeeplyNestedArraysThrow() {
        let depth = 100_000
        let text = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        XCTAssertThrowsError(try JSONReader().parse(text)) { error in
            XCTAssertEqual((error as? JSONError)?.kind, .nestingTooDeep)
        }
    }

    func testDeeplyNestedObjectsThrow() {
        let depth = 100_000
        let text = String(repeating: "{\"a\":", count: depth) + "1" + String(repeating: "}", count: depth)
        XCTAssertThrowsError(try Value(data: Data(text.utf8))) { error in
            XCTAssertEqual((error as? JSONError)?.kind, .nestingTooDeep)
        }
    }

    func testReaderDepthLimitIsExactAndConfigurable() throws {
        func nested(_ n: Int) -> String {
            String(repeating: "[", count: n) + String(repeating: "]", count: n)
        }
        let limit = JSONReader.defaultMaxDepth
        XCTAssertNoThrow(try JSONReader().parse(nested(limit)))
        XCTAssertThrowsError(try JSONReader().parse(nested(limit + 1)))
        XCTAssertNoThrow(try JSONReader(maxDepth: 3).parse(nested(3)))
        XCTAssertThrowsError(try JSONReader(maxDepth: 3).parse(nested(4)))
        XCTAssertThrowsError(try JSONReader(maxDepth: 0).parse("[]"))
        XCTAssertNoThrow(try JSONReader(maxDepth: 0).parse("1"))
    }

    // MARK: Query parser depth

    func testDeeplyNestedParenthesesThrow() {
        let n = 100_000
        let source = "$[?" + String(repeating: "(", count: n) + "@.a" + String(repeating: ")", count: n) + "]"
        XCTAssertThrowsError(try Query(source)) { error in
            guard case QueryError.nestingTooDeep = error else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testDeeplyNestedFilterQueriesThrow() {
        let n = 20_000
        let source = "$" + String(repeating: "[?@", count: n) + String(repeating: "]", count: n)
        XCTAssertThrowsError(try Query(source)) { error in
            guard case QueryError.nestingTooDeep = error else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testDeeplyNestedFunctionsAndLiteralsThrow() {
        let n = 5_000
        let fn = "$[?" + String(repeating: "length(", count: n) + "@" + String(repeating: ")", count: n) + "==1]"
        XCTAssertThrowsError(try Query(fn))
        let arr = "$[?@.a==" + String(repeating: "[", count: n) + String(repeating: "]", count: n) + "]"
        XCTAssertThrowsError(try Query(arr))
        let obj = "$[?@.a==" + String(repeating: "{\"k\":", count: n) + "1" + String(repeating: "}", count: n) + "]"
        XCTAssertThrowsError(try Query(obj))
    }

    func testQueryDepthLimitIsConfigurable() throws {
        func parens(_ n: Int) -> String {
            "$[?" + String(repeating: "(", count: n) + "@.a" + String(repeating: ")", count: n) + "]"
        }
        XCTAssertNoThrow(try Query(parens(50)))
        XCTAssertThrowsError(try Query(parens(50), maxNestingDepth: 10))
        XCTAssertNoThrow(try Query(parens(50), maxNestingDepth: 120))
    }

    // MARK: Regular expressions

    func testNestedQuantifierPatternRunsInLinearTime() throws {
        let subject = String(repeating: "a", count: 40) + "!"
        let doc = Value.array([.string(subject)])
        let start = Date()
        for source in ["$[?match(@, '(a+)+$')]", "$[?search(@, '(a+)+b')]", "$[?match(@, '(a|aa)+c')]"] {
            XCTAssertEqual(try Query(source).values(in: doc).count, 0, source)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testLongInputWithBigCountedPatternIsBounded() {
        let subject = String(repeating: "a", count: 20_000)
        let start = Date()
        XCTAssertTrue(IRegexp.search(subject, pattern: "(a{1,50}){1,20}b|a{500}"))
        XCTAssertFalse(IRegexp.fullMatch(subject, pattern: "(a{1,50}){1,20}"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testDeeplyNestedRegexGroupsAreInvalid() {
        let p = String(repeating: "(", count: 100_000) + "a" + String(repeating: ")", count: 100_000)
        XCTAssertFalse(IRegexp.isValid(p))
        XCTAssertFalse(IRegexp.search("a", pattern: p))
    }

    func testOversizedCountedRepetitionIsRejected() {
        XCTAssertFalse(IRegexp.isValid("((((a{1000}){1000}){1000}){1000})"))
    }

    // MARK: Numbers

    func testNonASCIIDigitsAreRejectedInNumbers() {
        // Arabic-Indic digit three: not a JSONPath digit.
        XCTAssertThrowsError(try Query("$[\u{0663}]"))
        XCTAssertThrowsError(try Query("$[1:\u{0663}]"))
        XCTAssertThrowsError(try Query("$[?@.a==\u{0663}]"))
    }
}
