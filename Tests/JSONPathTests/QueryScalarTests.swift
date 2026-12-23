import XCTest
@testable import JSONPath

/// RFC 9535 defines queries over Unicode scalar values. Swift
/// `Character`s are grapheme clusters, which join a quote, escape letter
/// or CR with what follows ("'\u{301}" and "\r\n" are one Character
/// each), so the parser must not work on Characters.
final class QueryScalarTests: XCTestCase {
    let doc = JSONValue.object([
        ("\u{301}", .number(JSONNumber(.int(1)))),
        ("\n\u{301}", .number(JSONNumber(.int(2)))),
        ("a", .number(JSONNumber(.int(3)))),
    ])

    func testStringLiteralMayStartWithCombiningMark() throws {
        XCTAssertEqual(try JSONPathQuery("$['\u{301}']").values(in: doc), [.number(JSONNumber(.int(1)))])
        XCTAssertEqual(try JSONPathQuery("$[\"\u{301}\"]").values(in: doc), [.number(JSONNumber(.int(1)))])
        XCTAssertEqual(try JSONPathQuery("$[?@ == '\u{301}']").values(in: .array([.string("\u{301}")])).count, 1)
    }

    func testEscapeFollowedByCombiningMark() throws {
        XCTAssertEqual(try JSONPathQuery("$['\\n\u{301}']").values(in: doc), [.number(JSONNumber(.int(2)))])
    }

    func testCRLFIsWhitespace() throws {
        let arr = JSONValue.array([.string("x"), .string("y"), .string("z")])
        XCTAssertEqual(try JSONPathQuery("$[0,\r\n2]").values(in: arr), [.string("x"), .string("z")])
        XCTAssertEqual(try JSONPathQuery("$[?@ ==\r\n'y']").values(in: arr), [.string("y")])
        XCTAssertEqual(try JSONPathQuery("$\r\n['a']").values(in: doc), [.number(JSONNumber(.int(3)))])
    }

    func testNormalizedPathsWithCombiningMarksParseAsQueries() throws {
        for node in try JSONPathQuery("$.*").evaluate(in: doc) {
            let again = try JSONPathQuery(node.path.string).evaluate(in: doc)
            XCTAssertEqual(again.map(\.path), [node.path])
            XCTAssertEqual(NormalizedPath(string: node.path.string), node.path)
        }
    }

    func testFunctionNamesAreASCII() {
        // `isLowercase` would accept "é"; RFC 9535 function names are a-z.
        XCTAssertThrowsError(try JSONPathQuery("$[?éx(@)]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?lengtħ(@)]"))
    }
}
