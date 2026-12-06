import XCTest
@testable import JSONPath

/// RFC 9535 defines queries over Unicode scalar values. Swift
/// `Character`s are grapheme clusters, which join a quote, escape letter
/// or CR with what follows ("'\u{301}" and "\r\n" are one Character
/// each), so the parser must not work on Characters.
final class QueryScalarTests: XCTestCase {
    let doc = Value.object([
        ("\u{301}", .number(Number(.int(1)))),
        ("\n\u{301}", .number(Number(.int(2)))),
        ("a", .number(Number(.int(3)))),
    ])

    func testStringLiteralMayStartWithCombiningMark() throws {
        XCTAssertEqual(try Query("$['\u{301}']").values(in: doc), [.number(Number(.int(1)))])
        XCTAssertEqual(try Query("$[\"\u{301}\"]").values(in: doc), [.number(Number(.int(1)))])
        XCTAssertEqual(try Query("$[?@ == '\u{301}']").values(in: .array([.string("\u{301}")])).count, 1)
    }

    func testEscapeFollowedByCombiningMark() throws {
        XCTAssertEqual(try Query("$['\\n\u{301}']").values(in: doc), [.number(Number(.int(2)))])
    }

    func testCRLFIsWhitespace() throws {
        let arr = Value.array([.string("x"), .string("y"), .string("z")])
        XCTAssertEqual(try Query("$[0,\r\n2]").values(in: arr), [.string("x"), .string("z")])
        XCTAssertEqual(try Query("$[?@ ==\r\n'y']").values(in: arr), [.string("y")])
        XCTAssertEqual(try Query("$\r\n['a']").values(in: doc), [.number(Number(.int(3)))])
    }

    func testNormalizedPathsWithCombiningMarksParseAsQueries() throws {
        for node in try Query("$.*").evaluate(in: doc) {
            let again = try Query(node.path.string).evaluate(in: doc)
            XCTAssertEqual(again.map(\.path), [node.path])
            XCTAssertEqual(NormalizedPath(string: node.path.string), node.path)
        }
    }

    func testFunctionNamesAreASCII() {
        // `isLowercase` would accept "é"; RFC 9535 function names are a-z.
        XCTAssertThrowsError(try Query("$[?éx(@)]"))
        XCTAssertThrowsError(try Query("$[?lengtħ(@)]"))
    }
}
