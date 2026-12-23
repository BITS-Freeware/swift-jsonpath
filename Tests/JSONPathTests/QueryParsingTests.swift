import JSONPath
import XCTest

final class QueryParsingTests: XCTestCase {

    // MARK: - Root identifier

    func testRootOnly() throws {
        let q = try JSONPathQuery("$")
        XCTAssertEqual(q.segments.count, 0)
    }

    func testMissingRoot() {
        XCTAssertThrowsError(try JSONPathQuery(".a")) {
            XCTAssertEqual($0 as? JSONPathError, .missingRoot)
        }
    }

    func testEmptyQuery() {
        XCTAssertThrowsError(try JSONPathQuery("")) {
            XCTAssertEqual($0 as? JSONPathError, .emptyQuery)
        }
    }

    func testRepeatedRootIsRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$$"))
    }

    func testRootFollowedByNumberIsRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$1"))
    }

    // MARK: - Child segments

    func testChildNameShorthand() throws {
        let q = try JSONPathQuery("$.a")
        XCTAssertEqual(q.segments.count, 1)
        XCTAssertEqual(q.segments[0].kind, .child)
        XCTAssertEqual(q.segments[0].selectors.count, 1)
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name selector")
        }
        XCTAssertEqual(n, "a")
    }

    func testChildWildcard() throws {
        let q = try JSONPathQuery("$.*")
        XCTAssertEqual(q.segments.count, 1)
        XCTAssertEqual(q.segments[0].kind, .child)
        guard case .wildcard = q.segments[0].selectors[0] else {
            return XCTFail("expected wildcard")
        }
    }

    func testChildBracketedName() throws {
        let q = try JSONPathQuery("$['a']")
        XCTAssertEqual(q.segments.count, 1)
        XCTAssertEqual(q.segments[0].kind, .child)
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "a")
    }

    func testChildBracketedDoubleQuotedName() throws {
        let q = try JSONPathQuery("$[\"a\"]")
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "a")
    }

    func testChildMultipleSelectors() throws {
        let q = try JSONPathQuery("$['a','b']")
        XCTAssertEqual(q.segments[0].selectors.count, 2)
    }

    func testChildSelectorLeadingCommaRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[,'a']"))
    }

    func testChildSelectorTrailingCommaRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$['a',]"))
    }

    func testChildSelectorSpaceInsteadOfCommaRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$['a' 'b']"))
    }

    func testChildUnclosedBracketRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$['a'"))
    }

    // MARK: - Descendant segments

    func testDescendantName() throws {
        let q = try JSONPathQuery("$..a")
        XCTAssertEqual(q.segments.count, 1)
        XCTAssertEqual(q.segments[0].kind, .descendant)
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "a")
    }

    func testDescendantWildcard() throws {
        let q = try JSONPathQuery("$..*")
        XCTAssertEqual(q.segments[0].kind, .descendant)
        guard case .wildcard = q.segments[0].selectors[0] else {
            return XCTFail("expected wildcard")
        }
    }

    func testDescendantBracketed() throws {
        let q = try JSONPathQuery("$..['a']")
        XCTAssertEqual(q.segments[0].kind, .descendant)
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "a")
    }

    func testBaldDescendantRejected() {
        // `..` with no selector is invalid
        XCTAssertThrowsError(try JSONPathQuery("$.."))
    }

    // MARK: - Name selectors and escapes

    func testNameShorthandUnicode() throws {
        let q = try JSONPathQuery("$.☺")
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "☺")
    }

    func testNameShorthandSupplementaryPlane() throws {
        let q = try JSONPathQuery("$.😀")
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "😀")
    }

    func testNameShorthandUnderscore() throws {
        let q = try JSONPathQuery("$._")
        // `_` is a valid name character
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "_")
    }

    func testNameShorthandHyphenRejected() {
        // `-` is not a valid name shorthand character
        XCTAssertThrowsError(try JSONPathQuery(".$-"))
    }

    func testNameShorthandNumberRejected() {
        // A bare number is an index, not a name
        XCTAssertThrowsError(try JSONPathQuery(".$1"))
    }

    func testQuotedNameWithEscapes() throws {
        let q = try JSONPathQuery("$['a\\nb']")
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "a\nb")
    }

    func testQuotedNameWithUnicodeEscape() throws {
        let q = try JSONPathQuery("$['\\u0041']")
        guard case .name(let n) = q.segments[0].selectors[0] else {
            return XCTFail("expected name")
        }
        XCTAssertEqual(n, "A")
    }

    func testQuotedNameWithInvalidEscapeRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$['\\q']"))
    }

    func testQuotedNameWithInvalidUnicodeEscapeRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$['\\uZZZZ']"))
    }

    func testUnterminatedStringRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$['abc"))
    }

    // MARK: - Index selectors

    func testIndexZero() throws {
        let q = try JSONPathQuery("$[0]")
        guard case .index(let i) = q.segments[0].selectors[0] else {
            return XCTFail("expected index")
        }
        XCTAssertEqual(i, 0)
    }

    func testIndexPositive() throws {
        let q = try JSONPathQuery("$[42]")
        guard case .index(let i) = q.segments[0].selectors[0] else {
            return XCTFail("expected index")
        }
        XCTAssertEqual(i, 42)
    }

    func testIndexNegative() throws {
        let q = try JSONPathQuery("$[-1]")
        guard case .index(let i) = q.segments[0].selectors[0] else {
            return XCTFail("expected index")
        }
        XCTAssertEqual(i, -1)
    }

    func testIndexLeadingZeroRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[01]"))
    }

    func testIndexNegativeZeroRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[-0]"))
    }

    func testIndexOutOfRangeRejected() {
        // 2^53 is outside the I-JSON range
        XCTAssertThrowsError(try JSONPathQuery("$[9007199254740993]"))
    }

    func testIndexAtMaxRange() throws {
        // 2^53 - 1 is the max I-JSON integer
        let q = try JSONPathQuery("$[9007199254740991]")
        guard case .index(let i) = q.segments[0].selectors[0] else {
            return XCTFail("expected index")
        }
        XCTAssertEqual(i, 9007199254740991)
    }

    func testIndexAtMinRange() throws {
        // -(2^53) + 1 is the min I-JSON integer
        let q = try JSONPathQuery("$[-9007199254740991]")
        guard case .index(let i) = q.segments[0].selectors[0] else {
            return XCTFail("expected index")
        }
        XCTAssertEqual(i, -9007199254740991)
    }

    // MARK: - Slice selectors

    func testSliceAll() throws {
        let q = try JSONPathQuery("$[::]")
        guard case .slice(let s, let e, let st) = q.segments[0].selectors[0] else {
            return XCTFail("expected slice")
        }
        XCTAssertNil(s)
        XCTAssertNil(e)
        XCTAssertNil(st)
    }

    func testSliceStartOnly() throws {
        let q = try JSONPathQuery("$[1:]")
        guard case .slice(let s, let e, let st) = q.segments[0].selectors[0] else {
            return XCTFail("expected slice")
        }
        XCTAssertEqual(s, 1)
        XCTAssertNil(e)
        XCTAssertNil(st)
    }

    func testSliceStartEnd() throws {
        let q = try JSONPathQuery("$[1:5]")
        guard case .slice(let s, let e, let st) = q.segments[0].selectors[0] else {
            return XCTFail("expected slice")
        }
        XCTAssertEqual(s, 1)
        XCTAssertEqual(e, 5)
        XCTAssertNil(st)
    }

    func testSliceFull() throws {
        let q = try JSONPathQuery("$[1:10:2]")
        guard case .slice(let s, let e, let st) = q.segments[0].selectors[0] else {
            return XCTFail("expected slice")
        }
        XCTAssertEqual(s, 1)
        XCTAssertEqual(e, 10)
        XCTAssertEqual(st, 2)
    }

    func testSliceNegativeStep() throws {
        let q = try JSONPathQuery("$[10:1:-2]")
        guard case .slice(let s, let e, let st) = q.segments[0].selectors[0] else {
            return XCTFail("expected slice")
        }
        XCTAssertEqual(s, 10)
        XCTAssertEqual(e, 1)
        XCTAssertEqual(st, -2)
    }

    func testSliceZeroStepIsParsed() throws {
        // A zero step is a valid slice (it selects nothing); the empty
        // result is an evaluation concern (M3), not a parse error.
        let q = try JSONPathQuery("$[1:2:0]")
        guard case .slice(let s, let e, let st) = q.segments[0].selectors[0] else {
            return XCTFail("expected slice")
        }
        XCTAssertEqual(s, 1)
        XCTAssertEqual(e, 2)
        XCTAssertEqual(st, 0)
    }

    func testSliceLeadingZeroRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[01:]"))
    }

    func testSliceNegativeZeroRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[-0:]"))
    }

    func testSliceOutOfRangeRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[9007199254740993:]"))
    }

    func testSliceStartOutOfRangeRejected() {
        // The I-JSON range applies to a slice start, not only a plain index.
        XCTAssertThrowsError(try JSONPathQuery("$[9007199254740993::]"))
        XCTAssertThrowsError(try JSONPathQuery("$[-9007199254740993::]"))
    }

    func testSliceStartBoundaryAccepted() {
        // The I-JSON boundaries themselves are valid slice starts.
        XCTAssertNoThrow(try JSONPathQuery("$[9007199254740991::]"))
        XCTAssertNoThrow(try JSONPathQuery("$[-9007199254740991::]"))
    }

    // MARK: - Filter selectors

    func testFilterExists() throws {
        let q = try JSONPathQuery("$[?@.a]")
        guard case .filter = q.segments[0].selectors[0] else {
            return XCTFail("expected filter")
        }
    }

    func testFilterComparison() throws {
        let q = try JSONPathQuery("$[?@.a==1]")
        guard case .filter = q.segments[0].selectors[0] else {
            return XCTFail("expected filter")
        }
    }

    func testFilterLogicalAnd() throws {
        let q = try JSONPathQuery("$[?@.a==1 && @.b==2]")
        guard case .filter = q.segments[0].selectors[0] else {
            return XCTFail("expected filter")
        }
    }

    func testFilterLogicalOr() throws {
        let q = try JSONPathQuery("$[?@.a==1 || @.b==2]")
        guard case .filter = q.segments[0].selectors[0] else {
            return XCTFail("expected filter")
        }
    }

    func testFilterNot() throws {
        let q = try JSONPathQuery("$[?!@.a]")
        guard case .filter = q.segments[0].selectors[0] else {
            return XCTFail("expected filter")
        }
    }

    func testFilterEmptyRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[?]"))
    }

    func testFilterNonSingularQueryRejected() {
        // `@.*` is non-singular
        XCTAssertThrowsError(try JSONPathQuery("$[?@.*==1]"))
    }

    func testFilterDescendantQueryRejected() {
        // A descendant segment (`@..a`) can match values at any depth, so it
        // is non-singular and cannot be compared.
        XCTAssertThrowsError(try JSONPathQuery("$[?@..a==1]"))
    }

    func testFilterSingularQueryAccepted() {
        // A single child name segment is singular and may be compared.
        XCTAssertNoThrow(try JSONPathQuery("$[?@.a==1]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?@[0]==1]"))
    }

    // MARK: - Whitespace

    func testNoLeadingWhitespace() {
        XCTAssertThrowsError(try JSONPathQuery(" $"))
    }

    func testNoTrailingWhitespace() {
        XCTAssertThrowsError(try JSONPathQuery("$ "))
    }

    func testNoWhitespaceInShorthand() {
        XCTAssertThrowsError(try JSONPathQuery("$. a"))
    }

    // MARK: - Error positions

    func testErrorPositionIsCarried() {
        do {
            _ = try JSONPathQuery("$[01]")
            XCTFail("expected throw")
        } catch let error as JSONPathError {
            // The error should carry a position
            switch error {
            case .unexpected(let pos, _):
                XCTAssertGreaterThanOrEqual(pos, 0)
            case .outOfRange(let pos):
                XCTAssertGreaterThanOrEqual(pos, 0)
            default:
                break
            }
        } catch {
            XCTFail("unexpected error type: \(error)")
        }
    }
}
