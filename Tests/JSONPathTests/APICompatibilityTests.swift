import Foundation
import XCTest
import JSONPath

/// The 0.1.0 initializers keep their exact signatures, so references
/// such as `strings.map(JSONPathQuery.init)` still compile.
final class APICompatibilityTests: XCTestCase {
    func testReleasedInitializersCanBeReferenced() throws {
        let makeQuery: (String) throws -> JSONPathQuery = JSONPathQuery.init
        let makeReader: () -> JSONReader = JSONReader.init
        let makeValue: (Data) throws -> JSONValue = JSONValue.init(data:)
        let doc = try makeValue(Data("[1]".utf8))
        XCTAssertEqual(try makeQuery("$[0]").values(in: doc), [.number(JSONNumber(.int(1)))])
        XCTAssertEqual(try makeReader().parse("[1]"), doc)
    }

    /// This module must not hide the standard library's `Comparable`.
    func testStandardNamesStayVisible() {
        func larger<T: Comparable>(_ a: T, _ b: T) -> T { a < b ? b : a }
        XCTAssertEqual(larger(1, 2), 2)
    }

    @available(*, deprecated, message: "Tests the old names.")
    func testOldNamesAreAliases() {
        XCTAssert(Value.self == JSONValue.self)
        XCTAssert(Number.self == JSONNumber.self)
        XCTAssert(ResultNode.self == JSONPathNode.self)
        XCTAssert(QueryError.self == JSONPathError.self)
        XCTAssert(FilterExpr.self == JSONPathQuery.Filter.self)
    }
}
