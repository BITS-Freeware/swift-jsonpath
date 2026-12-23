import Foundation
import XCTest
@testable import JSONPath

/// What RFC 9535 requires and the compliance suite does not test.
final class SpecificationTests: XCTestCase {
    private func paths(_ query: String, _ document: String) throws -> [String] {
        try JSONPathQuery(query).evaluate(in: JSONValue(data: Data(document.utf8))).map(\.path.string)
    }

    private func error(_ query: String) -> JSONPathError? {
        do { _ = try JSONPathQuery(query) } catch { return error as? JSONPathError }
        return nil
    }

    // MARK: - Selectors

    func testSlicesAnywhereInASelection() throws {
        XCTAssertEqual(try paths("$[1:3, 0]", "[1,2,3]"), ["$[1]", "$[2]", "$[0]"])
        XCTAssertEqual(try paths("$[ : , ::2 , 'a', :1: ]", "[1,2]"), ["$[0]", "$[1]", "$[0]", "$[0]"])
        for bad in ["$[1:2 3]", "$[1:2:3:4]", "$[:-]", "$[1:-0]", "$[::01]", "$[1:9007199254740992]", "$[-]"] {
            XCTAssertThrowsError(try JSONPathQuery(bad), bad)
        }
    }

    func testBackwardSliceFromBeforeTheStart() throws {
        // The start is normalized to a position below 0, where nothing is.
        XCTAssertEqual(try paths("$[-10::-1]", "[1,2,3]"), [])
        XCTAssertEqual(try paths("$[-3::-1]", "[1,2,3]"), ["$[0]"])
        XCTAssertEqual(try paths("$[10:-10:-2]", "[1,2,3]"), ["$[2]", "$[0]"])
        XCTAssertEqual(try paths("$[::-1]", "[]"), [])
        XCTAssertEqual(try paths("$[::9007199254740991]", "[1,2]"), ["$[0]"])
        XCTAssertEqual(try paths("$[::-9007199254740991]", "[1,2]"), ["$[1]"])
    }

    /// The algorithm of RFC 9535 2.3.4.2.2, for every small slice.
    func testEverySmallSlice() throws {
        for count in 0...4 {
            let document = JSONValue.array((0..<count).map { .number(JSONNumber(.int(Int64($0)))) })
            for start in -6...6 {
                for end in -6...6 {
                    for step in [-3, -2, -1, 0, 1, 2, 3] {
                        func normalize(_ i: Int) -> Int { i >= 0 ? i : count + i }
                        var expected: [Int] = []
                        if step > 0 {
                            var i = min(max(normalize(start), 0), count)
                            while i < min(max(normalize(end), 0), count) { expected.append(i); i += step }
                        } else if step < 0 {
                            var i = min(max(normalize(start), -1), count - 1)
                            while i > min(max(normalize(end), -1), count - 1) { expected.append(i); i += step }
                        }
                        let query = "$[\(start):\(end):\(step)]"
                        XCTAssertEqual(try JSONPathQuery(query).values(in: document), expected.map { .number(JSONNumber(.int(Int64($0)))) }, "\(query) of \(count)")
                    }
                }
            }
        }
    }

    // MARK: - Functions

    func testLengthOfAnObject() throws {
        XCTAssertEqual(try paths("$[?length(@) == 2]", #"[{"a":1,"b":2},{"a":1},[1,2],"é😀",2,null]"#), ["$[0]", "$[2]", "$[3]"])
        XCTAssertEqual(try paths("$[?length(@) == 0]", #"[{},[],"",0,false]"#), ["$[0]", "$[1]", "$[2]"])
    }

    func testFunctionsAreCheckedOnBothSidesOfAComparison() {
        for bad in ["count(1)", "match(@.a, 'x')", "nope(@)", "count(@.a, @.b)", "length(@.*)"] {
            XCTAssertNotNil(error("$[?1 == \(bad)]"), bad)
            XCTAssertNotNil(error("$[?\(bad) == 1]"), bad)
        }
        XCTAssertNil(error("$[?1 == count(@.*)]"))
    }

    func testArgumentsAreWellTyped() {
        let bad = [
            // A list of nodes is not a value.
            "match(@.*, 'a')", "search(@..a, 'a')", "match(@.a, @['a','b'])", "length(@..a) == 1",
            // A value is not a list of nodes.
            "count(length(@)) == 1", "value(count(@.*)) == 1", "count(count(@.*)) == 1",
            // A logical expression is neither.
            "length(match(@.a, 'x')) == 1", "match(@.a, @.b && @.c)", "count(@.a || @.b) == 1", "count(@.a == 1) == 1", "length(!@.a) == 1",
            // The arguments of an argument are checked too.
            "length(value(1)) == 1", "match(value(@.a, 1), 'x')", "length(what(@)) == 1",
        ]
        for expression in bad { XCTAssertNotNil(error("$[?\(expression)]"), expression) }
        for expression in ["match(@.a, null)", "search(true, 'a')", "length(value(@..a)) == 1", "match(value(@..a), @.b)", "length(length(@)) == 1"] {
            XCTAssertNil(error("$[?\(expression)]"), expression)
        }
    }

    func testFunctionErrorsAreQueryErrors() {
        guard case .invalidFunction(let position, let reason)? = error("$[?@.a && count(1) > 2]") else { return XCTFail("wrong error") }
        XCTAssertEqual(position, 10)
        XCTAssertFalse(reason.isEmpty)
        XCTAssertEqual(error("$[?@.a == 1 && @.* == 2]"), .nonSingular(position: 15))
    }

    func testNotAppliesToTestsAndParentheses() throws {
        XCTAssertNotNil(error("$[?!@.a == 1]"))
        XCTAssertEqual(try paths("$[?!(@.a == 1)]", #"[{"a":1},{"a":2}]"#), ["$[1]"])
        XCTAssertEqual(try paths("$[?!@.a]", #"[{"a":1},{"b":2}]"#), ["$[1]"])
    }

    // MARK: - Numbers

    func testLargeIntegersAreExact() throws {
        let document = #"[{"id":9007199254740993},{"id":9007199254740992},{"id":12345678901234567890},{"id":12345678901234567891.0}]"#
        XCTAssertEqual(try paths("$[?@.id == 9007199254740993]", document), ["$[0]"])
        XCTAssertEqual(try paths("$[?@.id < 9007199254740993]", document), ["$[1]"])
        XCTAssertEqual(try paths("$[?@.id == 12345678901234567890]", document), ["$[2]"])
        XCTAssertEqual(try paths("$[?@.id > 12345678901234567890]", document), ["$[3]"])
        struct Item: Decodable, Equatable { let id: UInt64 }
        let value = try JSONValue(data: Data(document.utf8))
        XCTAssertEqual(try JSONPathQuery("$[0]").single(Item.self, in: value), Item(id: 9_007_199_254_740_993))
        XCTAssertEqual(try JSONPathQuery("$[2]").single(Item.self, in: value), Item(id: 12_345_678_901_234_567_890))
        XCTAssertEqual(String(decoding: JSONSerializer().data(for: value), as: UTF8.self), document)
    }

    func testNumbersAreOrderedByValue() throws {
        let ascending = ["-1e400000", "-12345678901234567891", "-12345678901234567890", "-9223372036854775809", "-9223372036854775808", "-1.5", "-1e-400",
                         "0", "1e-401", "1e-400", "0.1", "0.10000000000000000001", "1", "9007199254740992", "9007199254740993",
                         "9223372036854775807", "9223372036854775808", "12345678901234567890", "12345678901234567890.5"].dropFirst()
        let numbers = try ascending.map { try XCTUnwrap(JSONNumber(jsonText: $0)) }
        for (i, a) in numbers.enumerated() {
            for (j, b) in numbers.enumerated() {
                XCTAssertEqual(a < b, i < j, "\(a) < \(b)")
                XCTAssertEqual(a == b, i == j, "\(a) == \(b)")
            }
        }
        for (a, b) in [("1", "1.0"), ("1e2", "100"), ("9007199254740993", "9007199254740993.0"), ("-0", "0"), ("0e99", "0"), ("1e20", "100000000000000000000")] {
            let (x, y) = (try XCTUnwrap(JSONNumber(jsonText: a)), try XCTUnwrap(JSONNumber(jsonText: b)))
            XCTAssertEqual(x, y)
            XCTAssertEqual(x.hashValue, y.hashValue)
            XCTAssertFalse(x < y || y < x)
        }
    }

    // MARK: - Reader and paths

    func testLoneSurrogatesAreRefused() {
        for text in [#""\udc00""#, #""\ud800""#, #""\ud800\ud800""#, #""\ud800x""#, #""\ud800\u0041""#] {
            XCTAssertThrowsError(try JSONReader().parse(text), text) { XCTAssertEqual(($0 as? JSONError)?.kind, .invalidEscape) }
        }
        XCTAssertEqual(try JSONReader().parse(#""a\ud83d\ude00\u00e9b""#), .string("a😀éb"))
    }

    func testColumnsCountBytes() {
        XCTAssertThrowsError(try JSONReader().parse("{\"é\\n\": tru}")) {
            XCTAssertEqual(($0 as? JSONError)?.column, 10)
            XCTAssertEqual(($0 as? JSONError)?.byteOffset, 9)
        }
    }

    func testRepeatedNamesInObjectsOfAnySize() throws {
        for count in [1, 7, 8, 9, 40] {
            let members = (0..<count).map { "\"k\($0)\":0" }.joined(separator: ",")
            XCTAssertNoThrow(try JSONReader().parse("{\(members)}"))
            for repeated in [0, count - 1] {
                XCTAssertThrowsError(try JSONReader().parse("{\(members),\"k\(repeated)\":1}")) { XCTAssertEqual(($0 as? JSONError)?.kind, .duplicateMemberName) }
            }
        }
    }

    func testOnlyNormalizedPathsAreParsed() {
        for bad in ["$[\"a\"]", #"$['\u0061']"#, #"$['\"']"#, #"$['\u000a']"#, #"$['\u001F']"#, "$[01]", "$[-1]", "$.a"] {
            XCTAssertNil(NormalizedPath(string: bad), bad)
        }
        for good in ["$", #"$['\n\u001f\'\\"']"#, "$[0]['é']"] { XCTAssertEqual(NormalizedPath(string: good)?.description, good) }
    }

    // MARK: - Speed

    func testLargeObjectsCompareInLinearTime() throws {
        let members = (0..<50_000).map { ("key \($0)", JSONValue.number(JSONNumber(.int(Int64($0))))) }
        let document = JSONValue.array([.object([("a", .object(members)), ("b", .object(members.reversed()))])])
        let start = Date()
        XCTAssertEqual(try JSONPathQuery("$[?@.a == @.b]").evaluate(in: document).count, 1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testAbsoluteQueriesInAFilterRunOnce() throws {
        let document = JSONValue.array((0..<20_000).map { .number(JSONNumber(.int(Int64($0)))) })
        let start = Date()
        XCTAssertEqual(try JSONPathQuery("$[?count($..*) == 20000 && @ < $[5]]").values(in: document).count, 5)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }
}
