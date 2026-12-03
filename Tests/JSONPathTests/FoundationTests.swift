import Foundation
import JSONPath
import XCTest

final class FoundationTests: XCTestCase {
    // MARK: - Value(data:)

    func testDataInit() throws {
        let data = Data("[1, \"two\", null, true, {\"a\": 1.5}]".utf8)
        let value = try Value(data: data)
        XCTAssertEqual(value, .array([
            .number(.init(.int(1))),
            .string("two"),
            .null,
            .bool(true),
            .object([("a", .number(.init(.double(1.5))))]),
        ]))
    }

    func testDataInitRejectsTrailingContent() {
        XCTAssertThrowsError(try Value(data: Data("1 2".utf8))) {
            XCTAssertEqual(($0 as? JSONError)?.kind, .trailingContent)
        }
    }

    // MARK: - Value(json:)

    func testJSONSerializationObjects() throws {
        let data = Data("""
        {"b": 1, "a": [true, null, 2.5, "x"], "c": {}}
        """.utf8)
        let any = try JSONSerialization.jsonObject(with: data)
        let value = try Value(json: any)
        XCTAssertEqual(value, .object([
            ("a", .array([.bool(true), .null, .number(.init(.double(2.5))), .string("x")])),
            ("b", .number(.init(.int(1)))),
            ("c", .object([])),
        ]))
    }

    func testJSONSerializationScalars() throws {
        XCTAssertEqual(try Value(json: NSNull()), .null)
        XCTAssertEqual(try Value(json: true), .bool(true))
        XCTAssertEqual(try Value(json: "s"), .string("s"))
        // Integers come back as NSNumber with integer storage.
        XCTAssertEqual(try Value(json: NSNumber(value: 42)),
                       .number(.init(.int(42))))
        // Doubles stay doubles.
        XCTAssertEqual(try Value(json: NSNumber(value: 1.5)),
                       .number(.init(.double(1.5))))
        // A JSON 1.0 (double storage, integral) becomes .int(1);
        // it compares equal to the double 1.0.
        XCTAssertEqual(try Value(json: NSNumber(value: 1.0)),
                       .number(.init(.double(1.0))))
    }

    func testJSONSerializationRejectsUnsupportedTypes() {
        XCTAssertThrowsError(try Value(json: NSDate())) {
            XCTAssertEqual($0 as? FoundationError,
                           FoundationError(.unsupportedType))
        }
    }

    // MARK: - Value(encodable:)

    struct Point: Encodable {
        let x: Int
        let y: Int
    }

    func testEncodableInit() throws {
        let value = try Value(encodable: Point(x: 3, y: -4))
        XCTAssertEqual(value, .object([
            ("x", .number(.init(.int(3)))),
            ("y", .number(.init(.int(-4)))),
        ]))
    }

    // MARK: - Query.single

    func testSingleResult() throws {
        let document = try JSONReader().parse(#"{"a": {"b": 7}}"#)
        let query = try Query("$.a.b")
        let value = try query.single(Int.self, in: document)
        XCTAssertEqual(value, 7)
    }

    func testSingleResultStruct() throws {
        struct Inner: Decodable { let b: Int }
        let document = try JSONReader().parse(#"{"a": {"b": 7}}"#)
        let query = try Query("$.a")
        let value = try query.single(Inner.self, in: document)
        XCTAssertEqual(value.b, 7)
    }

    func testSingleResultZeroMatches() throws {
        let document = try JSONReader().parse(#"{"a": 1}"#)
        let query = try Query("$.missing")
        XCTAssertThrowsError(try query.single(Int.self, in: document)) {
            XCTAssertEqual($0 as? FoundationError,
                           FoundationError(.resultCount(expected: 1, got: 0)))
        }
    }

    func testSingleResultMultipleMatches() throws {
        let document = try JSONReader().parse(#"{"a": [1, 2]}"#)
        let query = try Query("$.a[*]")
        XCTAssertThrowsError(try query.single(Int.self, in: document)) {
            XCTAssertEqual($0 as? FoundationError,
                           FoundationError(.resultCount(expected: 1, got: 2)))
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
