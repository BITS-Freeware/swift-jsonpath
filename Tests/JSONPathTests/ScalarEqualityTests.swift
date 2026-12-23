import XCTest
@testable import JSONPath

/// RFC 9535 compares strings and member names as sequences of Unicode
/// scalar values, with no normalization. Swift's `String ==` uses
/// canonical equivalence, under which "\u{E9}" (precomposed) equals
/// "e\u{301}" (decomposed); the library must keep them apart.
final class ScalarEqualityTests: XCTestCase {
    let precomposed = "\u{E9}"
    let decomposed = "e\u{301}"

    func testStringValuesCompareByScalars() {
        XCTAssertNotEqual(JSONValue.string(precomposed), JSONValue.string(decomposed))
        XCTAssertEqual(JSONValue.string(decomposed), JSONValue.string("e\u{301}"))
        XCTAssertNotEqual(
            JSONValue.object([(precomposed, .null)]),
            JSONValue.object([(decomposed, .null)])
        )
    }

    func testNameSelectorDoesNotNormalize() throws {
        let doc = JSONValue.object([(decomposed, .bool(true))])
        XCTAssertEqual(try JSONPathQuery("$['\(precomposed)']").values(in: doc), [])
        XCTAssertEqual(try JSONPathQuery("$['\(decomposed)']").values(in: doc), [.bool(true)])
    }

    func testFilterComparisonDoesNotNormalize() throws {
        let doc = JSONValue.array([.string(precomposed), .string(decomposed)])
        let eq = try JSONPathQuery("$[?@ == '\(decomposed)']").evaluate(in: doc)
        XCTAssertEqual(eq.map(\.path.string), ["$[1]"])
        // `<=` must agree with `<` and `==`: U+00E9 sorts after "e".
        let le = try JSONPathQuery("$[?@ <= '\(decomposed)']").evaluate(in: doc)
        XCTAssertEqual(le.map(\.path.string), ["$[1]"])
    }

    func testReaderKeepsCanonicallyEquivalentNamesApart() throws {
        let doc = try JSONReader().parse("{\"\(precomposed)\":1,\"\(decomposed)\":2}")
        guard case .object(let members) = doc else { return XCTFail("not an object") }
        XCTAssertEqual(members.count, 2)
        let one = JSONValue.number(JSONNumber(.int(1)))
        XCTAssertEqual(try JSONPathQuery("$['\(precomposed)']").values(in: doc), [one])
        XCTAssertThrowsError(try JSONReader().parse("{\"\(decomposed)\":1,\"\(decomposed)\":2}"))
    }

    func testNormalizedPathsCompareByScalars() {
        let a = NormalizedPath(steps: [.member(precomposed)])
        let b = NormalizedPath(steps: [.member(decomposed)])
        XCTAssertNotEqual(a, b)
        let doc = JSONValue.object([(decomposed, .null)])
        XCTAssertNil(a.value(in: doc))
        XCTAssertEqual(b.value(in: doc), .null)
    }
}
