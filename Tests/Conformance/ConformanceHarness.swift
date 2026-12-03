import Foundation
import JSONPath
import XCTest

/// One case from the JSONPath Compliance Test Suite (`cts.json`).
struct CTSCase {
    let name: String
    let selector: String
    let invalid: Bool
    /// The JSON document the selector is evaluated against.
    let document: Any?
    /// The expected result lists: one list for `result`, several for
    /// `results`. Only present for valid selectors.
    let expected: [[Any]]?
}

/// Loads the vendored compliance test suite.
enum CTS {
    /// All cases, in file order.
    static let all: [CTSCase] = load()

    static func load() -> [CTSCase] {
        guard
            let url = Bundle.module.url(
                forResource: "cts", withExtension: "json",
                subdirectory: "jsonpath-compliance-test-suite"
            ),
            let data = try? Data(contentsOf: url),
            let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tests = top["tests"] as? [[String: Any]]
        else {
            fatalError("could not load cts.json from test resources")
        }
        return tests.map { t in
            let expected: [[Any]]?
            if let result = t["result"] as? [Any] {
                // `result` is a single flat list of expected values.
                expected = [result]
            } else if let results = t["results"] as? [[Any]] {
                // `results` is a list of alternative result lists.
                expected = results
            } else {
                expected = nil
            }
            return CTSCase(
                name: t["name"] as? String ?? "<missing name>",
                selector: t["selector"] as? String ?? "",
                invalid: t["invalid_selector"] as? Bool ?? false,
                document: t["document"],
                expected: expected
            )
        }
    }
}

/// Runs every suite case and reports which ones fail.
///
/// A case passes when the library behaves the way the case requires:
/// an `invalid_selector` case passes when parsing throws; a valid case
/// passes when parsing succeeds and the evaluation result matches one
/// of the expected lists.
enum ConformanceRunner {
    struct Failure: CustomStringConvertible {
        let name: String
        let reason: String
        var description: String { "\(name): \(reason)" }
    }

    static func run() -> [Failure] {
        CTS.all.map { run($0) }.compactMap { $0 }
    }

    static func run(_ testCase: CTSCase) -> Failure? {
        do {
            let query = try Query(testCase.selector)
            if testCase.invalid {
                return Failure(
                    name: testCase.name,
                    reason: "selector is invalid but parsing succeeded"
                )
            }
            // M3: evaluate and compare against the expected result list.
            guard let document = testCase.document else {
                return Failure(
                    name: testCase.name,
                    reason: "valid case has no document"
                )
            }
            let docValue = try value(from: document)
            let result = try query.values(in: docValue)
            guard let expected = testCase.expected else {
                return Failure(
                    name: testCase.name,
                    reason: "valid case has no expected result"
                )
            }
            let matched = expected.contains { list in
                guard list.count == result.count else { return false }
                return zip(list, result).allSatisfy { any, v in
                    (try? Self.value(from: any)) == v
                }
            }
            if matched {
                return nil
            }
            return Failure(
                name: testCase.name,
                reason: "result \(result) does not match expected \(expected)"
            )
        } catch {
            if testCase.invalid {
                return nil // expected to fail to parse
            }
            return Failure(name: testCase.name, reason: String(describing: error))
        }
    }

    /// Converts a JSONSerialization `Any` into a `Value` by re-serializing
    /// it to JSON and parsing it with the library's own strict reader.
    ///
    /// This is portable (no CoreFoundation) and guarantees the expected
    /// values use exactly the same number semantics as the documents:
    /// the reader stores I-JSON integers as `Int64` and everything else
    /// as `Double`, so `1 == 1.0` and `1 != "1"` behave identically on
    /// both sides of the comparison.
    private static func value(from any: Any) throws -> Value {
        // JSONSerialization only serializes top-level arrays and objects.
        // Wrap a fragment (scalar) in an array, then unwrap it after
        // parsing.
        let isFragment = !(any is [Any]) && !(any is [String: Any])
        let payload: Any = isFragment ? [any] : any
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        let parsed = try JSONReader().parse(data)
        if isFragment {
            guard case .array(let elements) = parsed, elements.count == 1 else {
                throw QueryError.unexpected(position: -1, got: "expected a single value")
            }
            return elements[0]
        }
        return parsed
    }
}

final class ConformanceTests: XCTestCase {
    func testAllSuiteCases() throws {
        let failures = ConformanceRunner.run()
        let expected = Set(ExpectedFailures.names)
        let actual = Set(failures.map(\.name))

        let unexpected = actual.subtracting(expected).sorted()
        let stale = expected.subtracting(actual).sorted()

        var problems: [String] = []
        if !unexpected.isEmpty {
            problems.append("unexpected failures:\n  " + unexpected.joined(separator: "\n  "))
        }
        if !stale.isEmpty {
            problems.append("stale expected-failure entries:\n  " + stale.joined(separator: "\n  "))
        }
        if !problems.isEmpty {
            let summary = failures.prefix(999).map(\.description).joined(separator: "\n")
            XCTFail(
                "conformance mismatch (\(failures.count) failing of \(CTS.all.count)):\n"
                + problems.joined(separator: "\n")
                + (failures.count > 999 ? "\n(first 20 failures)\n" + summary : "")
            )
        }
    }

    func testCaseCountIsStable() throws {
        // The vendored suite has 738 cases; a change means it was
        // re-fetched and the expected-failure list must be reviewed.
        XCTAssertEqual(CTS.all.count, 738)
    }

    /// M1: every suite `document` must parse with the strict reader.
    func testEverySuiteDocumentParses() throws {
        var checked = 0
        for testCase in CTS.all where testCase.document != nil {
            let data = try JSONSerialization.data(
                withJSONObject: testCase.document!, options: []
            )
            _ = try JSONReader().parse(data)
            checked += 1
        }
        XCTAssertEqual(checked, 475)
    }
}
