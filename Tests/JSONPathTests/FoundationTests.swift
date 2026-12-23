import Foundation
@testable import JSONPath
import XCTest

final class FoundationTests: XCTestCase {
    // MARK: - Value(data:)

    func testDataInit() throws {
        let data = Data("[1, \"two\", null, true, {\"a\": 1.5}]".utf8)
        let value = try JSONValue(data: data)
        XCTAssertEqual(value, .array([
            .number(.init(.int(1))),
            .string("two"),
            .null,
            .bool(true),
            .object([("a", .number(.init(.double(1.5))))]),
        ]))
    }

    func testDataInitRejectsTrailingContent() {
        XCTAssertThrowsError(try JSONValue(data: Data("1 2".utf8))) {
            XCTAssertEqual(($0 as? JSONError)?.kind, .trailingContent)
        }
    }

    // MARK: - Value(json:)

    func testJSONSerializationObjects() throws {
        let data = Data("""
        {"b": 1, "a": [true, null, 2.5, "x"], "c": {}}
        """.utf8)
        let any = try JSONSerialization.jsonObject(with: data)
        let value = try JSONValue(json: any)
        XCTAssertEqual(value, .object([
            ("a", .array([.bool(true), .null, .number(.init(.double(2.5))), .string("x")])),
            ("b", .number(.init(.int(1)))),
            ("c", .object([])),
        ]))
    }

    func testJSONSerializationScalars() throws {
        XCTAssertEqual(try JSONValue(json: NSNull()), .null)
        XCTAssertEqual(try JSONValue(json: true), .bool(true))
        XCTAssertEqual(try JSONValue(json: "s"), .string("s"))
        // Integers come back as NSNumber with integer storage.
        XCTAssertEqual(try JSONValue(json: NSNumber(value: 42)),
                       .number(.init(.int(42))))
        // Doubles stay doubles.
        XCTAssertEqual(try JSONValue(json: NSNumber(value: 1.5)),
                       .number(.init(.double(1.5))))
        // A JSON 1.0 (double storage, integral) becomes .int(1);
        // it compares equal to the double 1.0.
        XCTAssertEqual(try JSONValue(json: NSNumber(value: 1.0)),
                       .number(.init(.double(1.0))))
    }

    /// Foundation on Apple platforms writes 1.1 as 1.1000000000000001.
    func testFoundationNumbersEqualTheirJSONText() throws {
        for (double, text) in [(1.1, "1.1"), (0.011, "0.011"), (-3.3, "-3.3"), (1.1e-300, "1.1e-300")] {
            let expected = try JSONValue(data: Data(text.utf8))
            XCTAssertEqual(try JSONValue(json: NSNumber(value: double)), expected)
            XCTAssertEqual(try JSONValue(json: ["a": [double]]), .object([("a", .array([expected]))]))
            XCTAssertEqual(try JSONValue(encodable: [double]), .array([expected]))
        }
    }

    func testOnlyTheDigitsFoundationWritesAreDropped() throws {
        let written = try XCTUnwrap(JSONNumber(jsonText: "1.1000000000000001"))
        XCTAssertNotEqual(written, JSONNumber(.double(1.1)))
        XCTAssertEqual(written.withoutFoundationDigits(), JSONNumber(.double(1.1)))
        XCTAssertEqual(written.withoutFoundationDigits().text, "1.1")
        for text in ["1.10000000000000005", "9223372036854775809", "0.1234567890123456789", "12"] {
            let number = try XCTUnwrap(JSONNumber(jsonText: text))
            XCTAssertEqual(number.withoutFoundationDigits().text, text)
        }
    }

    func testJSONSerializationRejectsUnsupportedTypes() {
        XCTAssertThrowsError(try JSONValue(json: NSDate())) {
            XCTAssertEqual($0 as? JSONBridgingError,
                           JSONBridgingError(.unsupportedType))
        }
    }

    // MARK: - Value(encodable:)

    struct Point: Encodable {
        let x: Int
        let y: Int
    }

    func testEncodableInit() throws {
        let value = try JSONValue(encodable: Point(x: 3, y: -4))
        XCTAssertEqual(value, .object([
            ("x", .number(.init(.int(3)))),
            ("y", .number(.init(.int(-4)))),
        ]))
    }

    // MARK: - Query.single

    func testSingleResult() throws {
        let document = try JSONReader().parse(#"{"a": {"b": 7}}"#)
        let query = try JSONPathQuery("$.a.b")
        let value = try query.single(Int.self, in: document)
        XCTAssertEqual(value, 7)
    }

    func testSingleResultStruct() throws {
        struct Inner: Decodable { let b: Int }
        let document = try JSONReader().parse(#"{"a": {"b": 7}}"#)
        let query = try JSONPathQuery("$.a")
        let value = try query.single(Inner.self, in: document)
        XCTAssertEqual(value.b, 7)
    }

    func testSingleResultZeroMatches() throws {
        let document = try JSONReader().parse(#"{"a": 1}"#)
        let query = try JSONPathQuery("$.missing")
        XCTAssertThrowsError(try query.single(Int.self, in: document)) {
            XCTAssertEqual($0 as? JSONBridgingError,
                           JSONBridgingError(.resultCount(expected: 1, got: 0)))
        }
    }

    func testSingleResultMultipleMatches() throws {
        let document = try JSONReader().parse(#"{"a": [1, 2]}"#)
        let query = try JSONPathQuery("$.a[*]")
        XCTAssertThrowsError(try query.single(Int.self, in: document)) {
            XCTAssertEqual($0 as? JSONBridgingError,
                           JSONBridgingError(.resultCount(expected: 1, got: 2)))
        }
    }

    // MARK: - JSONSerializer round-trip

    func testWriterRoundTrip() throws {
        // The JSON text contains a \" escape, a \n escape and a \u0001
        // escape; the writer must re-escape all of them.
        let source = "{\"s\": \"a\\\"b\\n\\u0001\", \"n\": [1, 2.5, -3], \"o\": {\"x\": null}}"
        let value = try JSONReader().parse(source)
        let data = JSONSerializer().data(for: value)
        let reparsed = try JSONReader().parse(data)
        XCTAssertEqual(reparsed, value)
    }
}
