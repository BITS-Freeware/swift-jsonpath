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
        XCTAssertThrowsError(try JSONValue(data: Data(text.utf8))) { error in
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
        XCTAssertThrowsError(try JSONPathQuery(source)) { error in
            guard case JSONPathError.nestingTooDeep = error else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testDeeplyNestedFilterQueriesThrow() {
        let n = 20_000
        let source = "$" + String(repeating: "[?@", count: n) + String(repeating: "]", count: n)
        XCTAssertThrowsError(try JSONPathQuery(source)) { error in
            guard case JSONPathError.nestingTooDeep = error else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testDeeplyNestedFunctionsAndLiteralsThrow() {
        let n = 5_000
        let fn = "$[?" + String(repeating: "length(", count: n) + "@" + String(repeating: ")", count: n) + "==1]"
        XCTAssertThrowsError(try JSONPathQuery(fn))
        let arr = "$[?@.a==" + String(repeating: "[", count: n) + String(repeating: "]", count: n) + "]"
        XCTAssertThrowsError(try JSONPathQuery(arr))
        let obj = "$[?@.a==" + String(repeating: "{\"k\":", count: n) + "1" + String(repeating: "}", count: n) + "]"
        XCTAssertThrowsError(try JSONPathQuery(obj))
    }

    func testLongLogicalChainsEvaluate() throws {
        // A flat chain is not nested, but it used to build a tree as deep
        // as the chain, and evaluating 100,000 operands overflowed the stack.
        let n = 100_000
        let doc = JSONValue.array([.object([("a", .number(JSONNumber(.int(1))))])])
        let or = "$[?" + Array(repeating: "@.b", count: n).joined(separator: "||") + "||@.a]"
        XCTAssertEqual(try JSONPathQuery(or).values(in: doc).count, 1)
        let and = "$[?" + Array(repeating: "@.a==1", count: n).joined(separator: "&&") + "]"
        XCTAssertEqual(try JSONPathQuery(and).values(in: doc).count, 1)
        let mixed = "$[?" + Array(repeating: "@.b&&@.a", count: 1_000).joined(separator: "||") + "]"
        XCTAssertEqual(try JSONPathQuery(mixed).values(in: doc).count, 0)
    }

    func testLongSegmentListsOverWideDocumentsAreCheap() throws {
        // Every selected node used to copy the rest of the segment list,
        // costing (nodes x segments).
        let doc = JSONValue.array(Array(repeating: .object([]), count: 5_000))
        let query = try JSONPathQuery("$[*]" + String(repeating: "['a']", count: 20_000))
        let start = Date()
        XCTAssertEqual(try query.values(in: doc), [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }

    func testQueryDepthLimitIsConfigurable() throws {
        func parens(_ n: Int) -> String {
            "$[?" + String(repeating: "(", count: n) + "@.a" + String(repeating: ")", count: n) + "]"
        }
        XCTAssertNoThrow(try JSONPathQuery(parens(50)))
        XCTAssertThrowsError(try JSONPathQuery(parens(50), maxNestingDepth: 10))
        XCTAssertNoThrow(try JSONPathQuery(parens(50), maxNestingDepth: 120))
    }

    // MARK: Regular expressions

    func testNestedQuantifierPatternRunsInLinearTime() throws {
        let subject = String(repeating: "a", count: 40) + "!"
        let doc = JSONValue.array([.string(subject)])
        let start = Date()
        for source in ["$[?match(@, '(a+)+$')]", "$[?search(@, '(a+)+b')]", "$[?match(@, '(a|aa)+c')]"] {
            XCTAssertEqual(try JSONPathQuery(source).values(in: doc).count, 0, source)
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

    func testNestedRepetitionOfEmptyGroupCompilesQuickly() {
        // `()` emits no instructions, so the instruction cap alone never
        // stopped `((((){1000}){1000}){1000}){1000}`: about 10^12 compile steps.
        let p = "((((){1000}){1000}){1000}){1000}"
        let start = Date()
        XCTAssertTrue(IRegexp.isValid(p))
        XCTAssertTrue(IRegexp.fullMatch("", pattern: p))
        XCTAssertFalse(IRegexp.fullMatch("a", pattern: p))
        XCTAssertTrue(IRegexp.fullMatch("ab", pattern: "a((){1000}){1000}b"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 4)
    }

    func testLargeCountedRepetitionIsBounded() {
        // Up to 9,000 live states for every input character: matching is
        // O(input x program), so a big program over a long string is the
        // matcher's worst case. Kept small for debug builds; release runs
        // about 4 ns per state step.
        let subject = String(repeating: "a", count: 2_000)
        let start = Date()
        XCTAssertFalse(IRegexp.search(subject, pattern: "(a{1000}){9}b"))
        XCTAssertTrue(IRegexp.search(subject + "b", pattern: "(a{1000}){2}b"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 4)
    }

    func testLongPropertyNameIsRejectedQuickly() {
        // Combining marks after `\p{L` used to be counted as part of one
        // character, so the name check never stopped and cost grew with
        // the square of the pattern length.
        let p = "\\p{L" + String(repeating: "\u{301}", count: 20_000) + "}"
        let start = Date()
        XCTAssertFalse(IRegexp.isValid(p))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    func testLargeCharacterClassesCostLittlePerCharacter() {
        // A class with thousands of members, repeated, used to be scanned
        // member by member for every live state and every input character.
        let cats = String(repeating: "\\p{Ll}", count: 2000) + "\\p{Lu}"
        var ranges = ""
        for v in 0x4E00..<0x55D0 { ranges.unicodeScalars.append(Unicode.Scalar(v)!) }
        let start = Date()
        XCTAssertFalse(IRegexp.search(String(repeating: "A", count: 300), pattern: "[\(cats)]{300}b"))
        XCTAssertTrue(IRegexp.search(String(repeating: "A", count: 300), pattern: "[\(cats)]{300}"))
        XCTAssertFalse(IRegexp.search(String(repeating: "\u{55CF}", count: 300), pattern: "[\(ranges)]{300}b"))
        XCTAssertTrue(IRegexp.search(String(repeating: "\u{55CF}", count: 300), pattern: "[\(ranges)]{300}"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    // MARK: Normalized paths

    func testLongNormalizedPathParsesInLinearTime() {
        // Each step used to remove the first element of an array, so
        // parsing cost grew with the square of the path length.
        let steps = (0..<40_000).map { i in i % 2 == 0 ? NormalizedPath.Step.index(Int64(i)) : .member("k\(i)") }
        let path = NormalizedPath(steps: steps)
        let start = Date()
        XCTAssertEqual(NormalizedPath(string: path.string), path)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testMalformedNormalizedPathsAreRejected() {
        for bad in ["$[+1]", "$[-1]", "$[01]", "$[1 ]", "$['\\u+041']", "$['\\u00g1']", "$[", "$['a'", "$['a]", "a"] {
            XCTAssertNil(NormalizedPath(string: bad), bad)
        }
        XCTAssertEqual(NormalizedPath(string: "$[0]['\\u001f']"), NormalizedPath(steps: [.index(0), .member("\u{1F}")]))
    }


    func testNonASCIIDigitsAreRejectedInNumbers() {
        // Arabic-Indic digit three: not a JSONPath digit.
        XCTAssertThrowsError(try JSONPathQuery("$[\u{0663}]"))
        XCTAssertThrowsError(try JSONPathQuery("$[1:\u{0663}]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?@.a==\u{0663}]"))
    }
}
