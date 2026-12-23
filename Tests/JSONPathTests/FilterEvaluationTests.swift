// Unit tests for filter selector evaluation (RFC 9535 2.3.5.2).
//
// A filter `[? expr ]` keeps the nodes for which `expr` is true. On an
// array the nodes are the elements; on an object they are the member
// values (so `@` is the value, not the object). Comparisons follow
// RFC 9535 2.3.5.2.2.

import XCTest
@testable import JSONPath

final class FilterEvaluationTests: XCTestCase {
    private let reader = JSONReader()

    private func values(_ selector: String, _ document: String) throws -> [JSONValue] {
        let query = try JSONPathQuery(selector)
        let doc = try reader.parse(document)
        return try query.values(in: doc)
    }

    // MARK: - Existence

    func testExistenceKeepsPresent() throws {
        let got = try values("$[?@.a]", "[{\"a\":\"b\",\"d\":\"e\"},{\"b\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("a", .string("b")), ("d", .string("e"))])
        ])
    }

    func testExistenceKeepsNull() throws {
        let got = try values("$[?@.a]", "[{\"a\":null,\"d\":\"e\"},{\"b\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("a", .null), ("d", .string("e"))])
        ])
    }

    func testExistenceRejectsAbsent() throws {
        let got = try values("$[?@.a]", "[{\"b\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [])
    }

    // MARK: - Equality

    func testEqualsNumber() throws {
        let got = try values("$[?@.a == 1]",
                             "[{\"a\":1,\"d\":\"e\"},{\"a\":\"c\",\"d\":\"f\"},{\"a\":2,\"d\":\"f\"},{\"a\":\"1\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("a", .number(JSONNumber(.int(1)))), ("d", .string("e"))])
        ])
    }

    func testEqualsString() throws {
        let got = try values("$[?@.a == \"1\"]",
                             "[{\"a\":\"1\",\"d\":\"e\"},{\"a\":1,\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("a", .string("1")), ("d", .string("e"))])
        ])
    }

    func testEqualsNull() throws {
        let got = try values("$[?@.a == null]",
                             "[{\"a\":null,\"d\":\"e\"},{\"a\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("a", .null), ("d", .string("e"))])
        ])
    }

    func testEqualsNullAbsentIsFalse() throws {
        // An absent `@.a` is an empty nodelist; `null` is not empty, so
        // equality is false.
        let got = try values("$[?@.a == null]",
                             "[{\"d\":\"e\"},{\"a\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [])
    }

    func testNotEqualsNullAbsentIsTrue() throws {
        let got = try values("$[?@.a != null]",
                             "[{\"d\":\"e\"},{\"a\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("d", .string("e"))]),
            .object([("a", .string("c")), ("d", .string("f"))])
        ])
    }

    func testEqualsBool() throws {
        let got = try values("$[?@.a == true]",
                             "[{\"a\":true,\"d\":\"e\"},{\"a\":\"c\",\"d\":\"f\"}]")
        XCTAssertEqual(got, [
            .object([("a", .bool(true)), ("d", .string("e"))])
        ])
    }

    // MARK: - Ordering

    func testLessThanNumber() throws {
        let got = try values("$[?@.a < 2]", "[{\"a\":1},{\"a\":2},{\"a\":3}]")
        XCTAssertEqual(got, [.object([("a", .number(JSONNumber(.int(1))))])])
    }

    func testLessEqualNumber() throws {
        let got = try values("$[?@.a <= 2]", "[{\"a\":1},{\"a\":2},{\"a\":3}]")
        XCTAssertEqual(got, [
            .object([("a", .number(JSONNumber(.int(1))))]),
            .object([("a", .number(JSONNumber(.int(2))))])
        ])
    }

    func testGreaterThanNumber() throws {
        let got = try values("$[?@.a > 2]", "[{\"a\":1},{\"a\":2},{\"a\":3}]")
        XCTAssertEqual(got, [.object([("a", .number(JSONNumber(.int(3))))])])
    }

    func testGreaterEqualNumber() throws {
        let got = try values("$[?@.a >= 2]", "[{\"a\":1},{\"a\":2},{\"a\":3}]")
        XCTAssertEqual(got, [
            .object([("a", .number(JSONNumber(.int(2))))]),
            .object([("a", .number(JSONNumber(.int(3))))])
        ])
    }

    func testLessThanString() throws {
        let got = try values("$[?@.a < \"b\"]", "[{\"a\":\"a\"},{\"a\":\"b\"},{\"a\":\"c\"}]")
        XCTAssertEqual(got, [.object([("a", .string("a"))])])
    }

    func testLessThanEmptyString() throws {
        // Nothing is less than the empty string.
        XCTAssertEqual(try values("$[?@.a < \"\"]", "[{\"a\":\"\"},{\"a\":\"a\"}]"), [])
    }

    func testOrderingAcrossTypesIsFalse() throws {
        // Numbers, strings, booleans and null are not ordered with each
        // other, so `<` is false.
        XCTAssertEqual(try values("$[?@.a < 1]", "[{\"a\":\"x\"}]"), [])
        XCTAssertEqual(try values("$[?@.a < \"1\"]", "[{\"a\":1}]"), [])
        XCTAssertEqual(try values("$[?@.a < true]", "[{\"a\":1}]"), [])
        XCTAssertEqual(try values("$[?@.a < null]", "[{\"a\":1}]"), [])
    }

    // MARK: - Deep equality

    func testEqualsArray() throws {
        // Array and object literals are not in the grammar of RFC 9535, but
        // two queries can select them.
        XCTAssertThrowsError(try JSONPathQuery("$[?@.a == [1,2]]"))
        let got = try values("$[?@.a == @.b].id", "[{\"id\":1,\"a\":[1,2],\"b\":[1,2]},{\"id\":2,\"a\":[1,2],\"b\":[1,3]}]")
        XCTAssertEqual(got, [.number(JSONNumber(.int(1)))])
    }

    func testEqualsObject() throws {
        XCTAssertThrowsError(try JSONPathQuery("$[?@.a == {\"x\":1}]"))
        let got = try values("$[?@.a == @.b].id", "[{\"id\":1,\"a\":{\"x\":1},\"b\":{\"x\":1}},{\"id\":2,\"a\":{\"x\":1},\"b\":{\"x\":2}}]")
        XCTAssertEqual(got, [.number(JSONNumber(.int(1)))])
    }

    // MARK: - Logical operators

    func testAndTrue() throws {
        let got = try values("$[?@.a == 1 && @.b == 2]", "[{\"a\":1,\"b\":2}]")
        XCTAssertEqual(got, [.object([("a", .number(JSONNumber(.int(1)))), ("b", .number(JSONNumber(.int(2))))])])
    }

    func testAndFalse() throws {
        let got = try values("$[?@.a == 1 && @.b == 3]", "[{\"a\":1,\"b\":2}]")
        XCTAssertEqual(got, [])
    }

    func testOrTrue() throws {
        let got = try values("$[?@.a == 1 || @.b == 2]", "[{\"a\":1,\"b\":9}]")
        XCTAssertEqual(got, [.object([("a", .number(JSONNumber(.int(1)))), ("b", .number(JSONNumber(.int(9))))])])
    }

    func testOrFalse() throws {
        let got = try values("$[?@.a == 1 || @.b == 2]", "[{\"c\":3}]")
        XCTAssertEqual(got, [])
    }

    func testNotExistence() throws {
        // `@.a` absent -> existence false -> NOT true.
        let got = try values("$[?!@.a]", "[{\"b\":2}]")
        XCTAssertEqual(got, [.object([("b", .number(JSONNumber(.int(2))))])])
    }

    func testNotExistencePresent() throws {
        let got = try values("$[?!@.a]", "[{\"a\":1}]")
        XCTAssertEqual(got, [])
    }

    func testPrecedenceAndBeforeOr() throws {
        // `(@.a == 1 && @.b == 2) || @.c == 3`
        let got = try values("$[?@.a == 1 && @.b == 2 || @.c == 3]",
                             "[{\"a\":1,\"b\":9,\"c\":3}]")
        XCTAssertEqual(got, [
            .object([("a", .number(JSONNumber(.int(1)))),
                     ("b", .number(JSONNumber(.int(9)))),
                     ("c", .number(JSONNumber(.int(3))))])
        ])
    }

    func testPrecedenceAndBeforeOrFalse() throws {
        let got = try values("$[?@.a == 1 && @.b == 2 || @.c == 3]",
                             "[{\"a\":1,\"b\":9,\"c\":9}]")
        XCTAssertEqual(got, [])
    }

    func testParentheses() throws {
        // `@.a == 1 && (@.b == 2 || @.c == 3)`
        let got = try values("$[?@.a == 1 && (@.b == 2 || @.c == 3)]",
                             "[{\"a\":1,\"b\":9,\"c\":3}]")
        XCTAssertEqual(got, [
            .object([("a", .number(JSONNumber(.int(1)))),
                     ("b", .number(JSONNumber(.int(9)))),
                     ("c", .number(JSONNumber(.int(3))))])
        ])
    }

    func testParenthesesFalse() throws {
        let got = try values("$[?@.a == 1 && (@.b == 2 || @.c == 3)]",
                             "[{\"a\":2,\"b\":9,\"c\":3}]")
        XCTAssertEqual(got, [])
    }

    // MARK: - Relative and absolute queries

    func testRelativeQuery() throws {
        let got = try values("$[?@.a.b == 1]", "[{\"a\":{\"b\":1}}]")
        XCTAssertEqual(got, [
            .object([("a", .object([("b", .number(JSONNumber(.int(1))))]))])])
    }

    func testAbsoluteQuery() throws {
        // `@` iterates the object's member values; `$.a` is the root's
        // `a` member. Only the member whose value equals `$.a` is kept.
        let got = try values("$[?@ == $.a]", "{\"a\":1,\"b\":2}")
        XCTAssertEqual(got, [.number(JSONNumber(.int(1)))])
    }

    // MARK: - Filter on a non-container

    func testFilterOnScalarSelectsNothing() throws {
        XCTAssertEqual(try values("$[?@.a]", "1"), [])
        XCTAssertEqual(try values("$[?@.a]", "\"x\""), [])
    }

    // MARK: - Order and composition

    func testFilterKeepsOrder() throws {
        let got = try values("$[?@ > 1]", "[1,2,3,4]")
        XCTAssertEqual(got, [
            .number(JSONNumber(.int(2))),
            .number(JSONNumber(.int(3))),
            .number(JSONNumber(.int(4)))
        ])
    }

    func testFilterAfterName() throws {
        let got = try values("$.items[?@.active == true]",
                             "{\"items\":[{\"active\":true,\"id\":1},{\"active\":false,\"id\":2}]}")
        XCTAssertEqual(got, [
            .object([("active", .bool(true)), ("id", .number(JSONNumber(.int(1))))])
        ])
    }
}
