import Foundation
import XCTest
import JSONPath

/// The 0.1.0 initializers keep their exact signatures, so references
/// such as `strings.map(Query.init)` still compile.
final class APICompatibilityTests: XCTestCase {
    func testReleasedInitializersCanBeReferenced() throws {
        let makeQuery: (String) throws -> Query = Query.init
        let makeReader: () -> JSONReader = JSONReader.init
        let makeValue: (Data) throws -> Value = Value.init(data:)
        let doc = try makeValue(Data("[1]".utf8))
        XCTAssertEqual(try makeQuery("$[0]").values(in: doc), [.number(Number(.int(1)))])
        XCTAssertEqual(try makeReader().parse("[1]"), doc)
    }
}
