import JSONPath
import XCTest

/// Parse-time well-typedness checks for the five standard function
/// extensions (RFC 9535 §2.4.3). These tests mirror the function-tagged
/// cases in the public JSONPath Compliance Test Suite.
final class FunctionWellTypednessTests: XCTestCase {

    // MARK: - count

    func testCountValid() {
        // count(query) -> number, must be compared, arg must be a query.
        XCTAssertNoThrow(try JSONPathQuery("$[?count(@.a)>1]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?count(@.*)==1]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?count(@..*)>2]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?count(@['a','d'])>1]"))
    }

    func testCountInvalid() {
        // Wrong arity.
        XCTAssertThrowsError(try JSONPathQuery("$[?count()==1]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?count(@.a,@.b)==1]"))
        // Non-query (literal) arg.
        XCTAssertThrowsError(try JSONPathQuery("$[?count(1)>2]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?count('string')>2]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?count(true)>2]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?count(false)>2]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?count(null)>2]"))
        // Result must be compared (not a bare test-expr).
        XCTAssertThrowsError(try JSONPathQuery("$[?count(@..*)]"))
    }

    // MARK: - length

    func testLengthValid() {
        // length(query) -> number, must be compared, arg can be query or
        // literal, if query then must be singular.
        XCTAssertNoThrow(try JSONPathQuery("$[?length(@)==2]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?length(@.a)>=2]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?length(1)>=2]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?length(true)>=2]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?length(false)>=2]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?length(null)>=2]"))
        // Nested function arg.
        XCTAssertNoThrow(try JSONPathQuery("$[?length(value(@.a))>0]"))
    }

    func testLengthInvalid() {
        // Wrong arity.
        XCTAssertThrowsError(try JSONPathQuery("$[?length()==1]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?length(@.a,@.b)==1]"))
        // Non-singular query arg.
        XCTAssertThrowsError(try JSONPathQuery("$[?length(@.*)<3]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?length(@[1, 2])<3]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?length(@['a', 'b'])<3]"))
        // Result must be compared (not a bare test-expr).
        XCTAssertThrowsError(try JSONPathQuery("$[?length(@.a)]"))
    }

    // MARK: - match

    func testMatchValid() {
        // match(query, str) -> bool, must NOT be compared.
        XCTAssertNoThrow(try JSONPathQuery("$[?match(@.a, 'a.*')]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?match(@, '.')]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?match(1, 'a.*')]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?match(@.a, 1)]"))
        // Negated.
        XCTAssertNoThrow(try JSONPathQuery("$[?!match(@.a, 'a.*')]"))
        // Second arg can be a root-query or a function.
        XCTAssertNoThrow(try JSONPathQuery("$.values[?match(@, $.regex)]"))
        XCTAssertNoThrow(try JSONPathQuery("$.values[?match(@.a, value($..['regex']))]"))
    }

    func testMatchInvalid() {
        // Result must NOT be compared.
        XCTAssertThrowsError(try JSONPathQuery("$[?match(@.a)==1]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?match(@.a, 'a.*')==true]"))
        // Wrong arity.
        XCTAssertThrowsError(try JSONPathQuery("$[?match(@.a)==1]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?match(@.a,@.b,@.c)==1]"))
    }

    // MARK: - search

    func testSearchValid() {
        // search(query, str) -> bool, must NOT be compared.
        XCTAssertNoThrow(try JSONPathQuery("$[?search(@.a, 'a.*')]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?search(@, '.')]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?search(1, 'a.*')]"))
        XCTAssertNoThrow(try JSONPathQuery("$[?search(@.a, 1)]"))
        // Negated.
        XCTAssertNoThrow(try JSONPathQuery("$[?!search(@.a, 'a.*')]"))
        // Second arg can be a root-query or a function.
        XCTAssertNoThrow(try JSONPathQuery("$.values[?search(@, $.regex)]"))
        XCTAssertNoThrow(try JSONPathQuery("$.values[?search(@, value($..['regex']))]"))
    }

    func testSearchInvalid() {
        // Result must NOT be compared.
        XCTAssertThrowsError(try JSONPathQuery("$[?search(@.a, 'a.*')==true]"))
        // Wrong arity.
        XCTAssertThrowsError(try JSONPathQuery("$[?search(@.a)]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?search(@.a,@.b,@.c)]"))
    }

    // MARK: - value

    func testValueValid() {
        // value(query) -> value, must be compared, arg must be a query.
        XCTAssertNoThrow(try JSONPathQuery("$[?value(@.*)==4]"))
        XCTAssertNoThrow(try JSONPathQuery("$.values[?length(@.a) == value($..c)]"))
    }

    func testValueInvalid() {
        // Wrong arity.
        XCTAssertThrowsError(try JSONPathQuery("$[?value()==4]"))
        XCTAssertThrowsError(try JSONPathQuery("$[?value(@.a,@.b)==4]"))
        // Result must be compared (not a bare test-expr).
        XCTAssertThrowsError(try JSONPathQuery("$[?value(@.a)]"))
    }

    // MARK: - cross-function

    func testFunctionOnRightSideOfComparison() {
        // A function may appear on either side of a comparison.
        XCTAssertNoThrow(try JSONPathQuery("$[?@.a == length(@.b)]"))
        XCTAssertNoThrow(try JSONPathQuery("$..[?length(@)==length($[0].a)]"))
    }

    func testUnknownFunctionRejected() {
        XCTAssertThrowsError(try JSONPathQuery("$[?foo(@.a)==1]"))
    }
}
