import JSONPath
import XCTest

final class JSONReaderTests: XCTestCase {
    func assertFails(_ source: String, _ kind: JSONError.Kind, file: StaticString = #filePath, line: UInt = #line) {
        assertFails(Data(source.utf8), kind, file: file, line: line)
    }

    func assertFails(_ source: Data, _ kind: JSONError.Kind, file: StaticString = #filePath, line: UInt = #line) {
        do {
            _ = try JSONReader().parse(source)
            XCTFail("expected failure with \(kind)", file: file, line: line)
        } catch let error as JSONError {
            XCTAssertEqual(error.kind, kind, file: file, line: line)
        } catch {
            XCTFail("unexpected error \(error)", file: file, line: line)
        }
    }

    // Strict RFC 8259: trailing content is rejected.
    func testTrailingContentIsRejected() {
        assertFails("1 2", .trailingContent)
        assertFails("\"a\" \"b\"", .trailingContent)
        assertFails("[] []", .trailingContent)
    }

    func testEmptyInputIsRejected() {
        assertFails("", .unexpectedEnd)
        assertFails(" ", .unexpectedEnd)
    }

    func testUnterminatedString() {
        assertFails("\"abc", .unexpectedEnd)
    }

    func testUnescapedControlCharacter() {
        assertFails("\"a\nb\"", .unescapedControlCharacter)
    }

    func testInvalidEscape() {
        assertFails("\"\\q\"", .invalidEscape)
        assertFails("\"\\\"", .unexpectedEnd)
    }

    func testInvalidHexEscape() {
        assertFails("\"\\u00G1\"", .invalidEscape)
        assertFails("\"\\u12\"", .invalidEscape)
    }

    func testLoneSurrogatesInSource() {
        // A raw high surrogate byte sequence is invalid UTF-8.
        assertFails(Data([0x22, 0xED, 0xA0, 0x80, 0x22]), .invalidUTF8)
    }

    func testInvalidUTF8InString() {
        // 0xC0 0x80 is an overlong encoding of NUL.
        assertFails(Data([0x22, 0xC0, 0x80, 0x22]), .invalidUTF8)
    }

    func testInvalidNumbers() {
        assertFails("01", .invalidNumber)
        assertFails("-01", .invalidNumber)
        assertFails("1.", .invalidNumber)
        assertFails(".5", .unexpectedCharacter)
        assertFails("1e", .invalidNumber)
        assertFails("1e+", .invalidNumber)
        assertFails("1e99999999999999999999", .invalidNumber)
        assertFails("NaN", .unexpectedCharacter)
        assertFails("Infinity", .unexpectedCharacter)
    }

    func testDuplicateMemberNames() {
        assertFails("{\"a\": 1, \"a\": 2}", .duplicateMemberName)
        assertFails("{\"a\": 1, \"a\": 2, \"b\": 3}", .duplicateMemberName)
    }

    func testSameKeyInNestedObjectsIsAllowed() throws {
        let value = try JSONReader().parse("{\"a\": {\"a\": 1}}")
        guard case .object(let outer) = value else {
            return XCTFail("expected object")
        }
        XCTAssertEqual(outer.map(\.0), ["a"])
    }

    func testMalformedContainers() {
        assertFails("[1,", .unexpectedEnd)
        assertFails("[1 2]", .unexpectedCharacter)
        assertFails("{\"a\" 1}", .unexpectedCharacter)
        assertFails("{\"a\"}", .unexpectedCharacter)
        assertFails("{a: 1}", .unexpectedCharacter)
        assertFails("[,]", .unexpectedCharacter)
        assertFails("[1,,2]", .unexpectedCharacter)
    }

    func testErrorPosition() throws {
        do {
            _ = try JSONReader().parse("{\"a\": 1, \"b\": }")
            XCTFail("expected failure")
        } catch let error as JSONError {
            XCTAssertEqual(error.line, 1)
            XCTAssertEqual(error.column, 15)
        }
    }

    func testWhitespaceBetweenTokens() throws {
        XCTAssertEqual(
            try JSONReader().parse(" [ 1 , 2 ] "),
            .array([.number(JSONNumber(.int(1))), .number(JSONNumber(.int(2)))])
        )
        XCTAssertEqual(
            try JSONReader().parse("{\n\"a\" : true\n}"),
            .object([("a", .bool(true))])
        )
    }

    func testDeeplyNestedValues() throws {
        let source = "[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]"
        let value = try JSONReader().parse(source)
        var current = value
        for _ in 0..<20 {
            guard case .array(let inner) = current, inner.count == 1 else {
                return XCTFail("expected nested arrays")
            }
            current = inner[0]
        }
        XCTAssertEqual(current, .number(JSONNumber(.int(1))))
    }
}
