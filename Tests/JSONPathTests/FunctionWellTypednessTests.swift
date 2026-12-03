import JSONPath
import XCTest

/// Parse-time well-typedness checks for the five standard function
/// extensions (RFC 9535 §2.4.3). These tests mirror the function-tagged
/// cases in the public JSONPath Compliance Test Suite.
final class FunctionWellTypednessTests: XCTestCase {

    // MARK: - count

    func testCountValid() {
        // count(query) -> number, must be compared, arg must be a query.
        XCTAssertNoThrow(try Query("$[?count(@.a)>1]"))
        XCTAssertNoThrow(try Query("$[?count(@.*)==1]"))
        XCTAssertNoThrow(try Query("$[?count(@..*)>2]"))
        XCTAssertNoThrow(try Query("$[?count(@['a','d'])>1]"))
    }

    func testCountInvalid() {
        // Wrong arity.
        XCTAssertThrowsError(try Query("$[?count()==1]"))
        XCTAssertThrowsError(try Query("$[?count(@.a,@.b)==1]"))
        // Non-query (literal) arg.
        XCTAssertThrowsError(try Query("$[?count(1)>2]"))
        XCTAssertThrowsError(try Query("$[?count('string')>2]"))
        XCTAssertThrowsError(try Query("$[?count(true)>2]"))
        XCTAssertThrowsError(try Query("$[?count(false)>2]"))
        XCTAssertThrowsError(try Query("$[?count(null)>2]"))
        // Result must be compared (not a bare test-expr).
        XCTAssertThrowsError(try Query("$[?count(@..*)]"))
    }

    // MARK: - length

    func testLengthValid() {
        // length(query) -> number, must be compared, arg can be query or
        // literal, if query then must be singular.
        XCTAssertNoThrow(try Query("$[?length(@)==2]"))
        XCTAssertNoThrow(try Query("$[?length(@.a)>=2]"))
        XCTAssertNoThrow(try Query("$[?length(1)>=2]"))
        XCTAssertNoThrow(try Query("$[?length(true)>=2]"))
        XCTAssertNoThrow(try Query("$[?length(false)>=2]"))
        XCTAssertNoThrow(try Query("$[?length(null)>=2]"))
        // Nested function arg.
        XCTAssertNoThrow(try Query("$[?length(value(@.a))>0]"))
    }

    func testLengthInvalid() {
        // Wrong arity.
        XCTAssertThrowsError(try Query("$[?length()==1]"))
        XCTAssertThrowsError(try Query("$[?length(@.a,@.b)==1]"))
        // Non-singular query arg.
        XCTAssertThrowsError(try Query("$[?length(@.*)<3]"))
        XCTAssertThrowsError(try Query("$[?length(@[1, 2])<3]"))
        XCTAssertThrowsError(try Query("$[?length(@['a', 'b'])<3]"))
        // Result must be compared (not a bare test-expr).
        XCTAssertThrowsError(try Query("$[?length(@.a)]"))
    }

    // MARK: - match

    func testMatchValid() {
        // match(query, str) -> bool, must NOT be compared.
        XCTAssertNoThrow(try Query("$[?match(@.a, 'a.*')]"))
        XCTAssertNoThrow(try Query("$[?match(@, '.')]"))
        XCTAssertNoThrow(try Query("$[?match(1, 'a.*')]"))
        XCTAssertNoThrow(try Query("$[?match(@.a, 1)]"))
        // Negated.
        XCTAssertNoThrow(try Query("$[?!match(@.a, 'a.*')]"))
        // Second arg can be a root-query or a function.
        XCTAssertNoThrow(try Query("$.values[?match(@, $.regex)]"))
        XCTAssertNoThrow(try Query("$.values[?match(@.a, value($..['regex']))]"))
    }

    func testMatchInvalid() {
        // Result must NOT be compared.
        XCTAssertThrowsError(try Query("$[?match(@.a)==1]"))
        XCTAssertThrowsError(try Query("$[?match(@.a, 'a.*')==true]"))
        // Wrong arity.
        XCTAssertThrowsError(try Query("$[?match(@.a)==1]"))
        XCTAssertThrowsError(try Query("$[?match(@.a,@.b,@.c)==1]"))
    }

    // MARK: - search

    func testSearchValid() {
        // search(query, str) -> bool, must NOT be compared.
        XCTAssertNoThrow(try Query("$[?search(@.a, 'a.*')]"))
        XCTAssertNoThrow(try Query("$[?search(@, '.')]"))
        XCTAssertNoThrow(try Query("$[?search(1, 'a.*')]"))
        XCTAssertNoThrow(try Query("$[?search(@.a, 1)]"))
        // Negated.
        XCTAssertNoThrow(try Query("$[?!search(@.a, 'a.*')]"))
        // Second arg can be a root-query or a function.
        XCTAssertNoThrow(try Query("$.values[?search(@, $.regex)]"))
        XCTAssertNoThrow(try Query("$.values[?search(@, value($..['regex']))]"))
    }

    func testSearchInvalid() {
        // Result must NOT be compared.
        XCTAssertThrowsError(try Query("$[?search(@.a, 'a.*')==true]"))
        // Wrong arity.
        XCTAssertThrowsError(try Query("$[?search(@.a)]"))
        XCTAssertThrowsError(try Query("$[?search(@.a,@.b,@.c)]"))
    }

    // MARK: - value

    func testValueValid() {
        // value(query) -> value, must be compared, arg must be a query.
        XCTAssertNoThrow(try Query("$[?value(@.*)==4]"))
        XCTAssertNoThrow(try Query("$.values[?length(@.a) == value($..c)]"))
    }

    func testValueInvalid() {
        // Wrong arity.
        XCTAssertThrowsError(try Query("$[?value()==4]"))
        XCTAssertThrowsError(try Query("$[?value(@.a,@.b)==4]"))
        // Result must be compared (not a bare test-expr).
        XCTAssertThrowsError(try Query("$[?value(@.a)]"))
    }

    // MARK: - cross-function

    func testFunctionOnRightSideOfComparison() {
        // A function may appear on either side of a comparison.
        XCTAssertNoThrow(try Query("$[?@.a == length(@.b)]"))
        XCTAssertNoThrow(try Query("$..[?length(@)==length($[0].a)]"))
    }

    func testUnknownFunctionRejected() {
        XCTAssertThrowsError(try Query("$[?foo(@.a)==1]"))
    }
}
