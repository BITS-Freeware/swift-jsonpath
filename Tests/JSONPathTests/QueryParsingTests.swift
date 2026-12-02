import JSONPath
import XCTest

final class QueryParsingTests: XCTestCase {
    func testEmptyQueryIsRejected() {
        XCTAssertThrowsError(try Query("")) {
            XCTAssertEqual($0 as? QueryError, .emptyQuery)
        }
    }

    func testNonEmptySourceParsesForNow() throws {
        // M0 stub: any non-empty source parses. Real grammar checks
        // land in M2.
        let query = try Query("$")
        XCTAssertEqual(query.source, "$")
    }
}
