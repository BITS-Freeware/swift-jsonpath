import JSONPath
import XCTest

final class ValueTests: XCTestCase {
    // Every value kind.
    func testNull() throws {
        XCTAssertEqual(try JSONReader().parse("null"), .null)
    }

    func testBools() throws {
        XCTAssertEqual(try JSONReader().parse("true"), .bool(true))
        XCTAssertEqual(try JSONReader().parse("false"), .bool(false))
    }

    func testStrings() throws {
        XCTAssertEqual(try JSONReader().parse("\"\""), .string(""))
        XCTAssertEqual(try JSONReader().parse("\"hello\""), .string("hello"))
        // All the standard escapes, decoded.
        XCTAssertEqual(
            try JSONReader().parse("\"\\\"\\\\\\/\\b\\f\\n\\r\\t\""),
            .string("\"\\/\u{08}\u{0C}\n\r\t")
        )
        XCTAssertEqual(try JSONReader().parse("\"\\u0041\""), .string("A"))
        XCTAssertEqual(try JSONReader().parse("\"\\u00e9\""), .string("é"))
        // Supplementary plane via surrogate pair.
        XCTAssertEqual(try JSONReader().parse("\"\\ud83d\\ude00\""),
                       .string("😀"))
        // Raw UTF-8 in the source.
        XCTAssertEqual(try JSONReader().parse("\"é☺\""), .string("é☺"))
    }

    func testArrays() throws {
        XCTAssertEqual(try JSONReader().parse("[]"), .array([]))
        XCTAssertEqual(
            try JSONReader().parse("[1, \"two\", null, true, [3]]"),
            .array([
                .number(JSONNumber(.int(1))),
                .string("two"),
                .null,
                .bool(true),
                .array([.number(JSONNumber(.int(3)))]),
            ])
        )
    }

    func testObjectsKeepMemberOrder() throws {
        let value = try JSONReader().parse("{\"b\": 1, \"a\": 2}")
        guard case .object(let members) = value else {
            return XCTFail("expected object")
        }
        XCTAssertEqual(members.map(\.0), ["b", "a"])
    }

    // Number equality across forms (RFC 9535 2.3.5.2.2).
    func testNumberEqualityAcrossForms() throws {
        let one = try JSONReader().parse("1")
        let oneDotZero = try JSONReader().parse("1.0")
        let oneExp = try JSONReader().parse("1e0")
        XCTAssertEqual(one, oneDotZero)
        XCTAssertEqual(one, oneExp)
        XCTAssertEqual(oneDotZero, oneExp)
    }

    func testNumberInequality() throws {
        let one = try JSONReader().parse("1")
        let two = try JSONReader().parse("2")
        XCTAssertNotEqual(one, two)
        let pointFive = try JSONReader().parse("0.5")
        XCTAssertNotEqual(one, pointFive)
    }

    func testIntegersAreExact() throws {
        let max = try JSONReader().parse("9007199254740991")
        let maxPlus = try JSONReader().parse("9007199254740992")
        guard case .number(let n) = max, case .int(let i) = n.storage else {
            return XCTFail("expected exact integer")
        }
        XCTAssertEqual(i, 9007199254740991)
        guard case .number(let n2) = maxPlus, case .int(let j) = n2.storage else {
            return XCTFail("expected exact integer")
        }
        XCTAssertEqual(j, 9007199254740992)
    }

    func testNegativeIJSONMin() throws {
        let min = try JSONReader().parse("-9007199254740991")
        guard case .number(let n) = min, case .int(let i) = n.storage else {
            return XCTFail("expected exact integer")
        }
        XCTAssertEqual(i, -9007199254740991)
    }

    // Object equality ignores member order.
    func testObjectEqualityIgnoresOrder() throws {
        let a = try JSONReader().parse("{\"x\": 1, \"y\": 2}")
        let b = try JSONReader().parse("{\"y\": 2, \"x\": 1}")
        XCTAssertEqual(a, b)
    }

    func testObjectEqualityRequiresSameMembers() throws {
        let a = try JSONReader().parse("{\"x\": 1}")
        let b = try JSONReader().parse("{\"x\": 1, \"y\": 2}")
        XCTAssertNotEqual(a, b)
        let c = try JSONReader().parse("{\"x\": 2}")
        XCTAssertNotEqual(a, c)
    }

    func testDifferentKindsAreNotEqual() {
        XCTAssertNotEqual(JSONValue.null, JSONValue.bool(false))
        XCTAssertNotEqual(JSONValue.bool(true), JSONValue.number(JSONNumber(.int(1))))
        XCTAssertNotEqual(JSONValue.string("1"), JSONValue.number(JSONNumber(.int(1))))
        XCTAssertNotEqual(JSONValue.array([]), JSONValue.object([]))
    }
}
