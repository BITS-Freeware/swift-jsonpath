import XCTest
@testable import JSONPath

final class ValidProbeTests: XCTestCase {
    func testProbe() {
        let cases = CTS.load()
        var rejected = 0
        var groups: [String: [String]] = [:]
        for c in cases where !c.invalid {
            do {
                _ = try Query(c.selector)
            } catch {
                rejected += 1
                let key = String(describing: error)
                    .replacingOccurrences(of: "position: [0-9]+", with: "position: N")
                groups[key, default: []].append(c.selector)
            }
        }
        print("VALID_REJECTED_COUNT=\(rejected)")
        for (k, v) in groups.sorted(by: { $0.value.count > $1.value.count }) {
            print("GROUP(\(v.count)) \(k)")
            for s in v.prefix(5) { print("  \(s)") }
        }
    }
}
