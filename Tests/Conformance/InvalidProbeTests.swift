import XCTest
@testable import JSONPath

final class InvalidProbeTests: XCTestCase {
    func testProbe() {
        let cases = CTS.load()
        var accepted: [String] = []
        for t in cases where t.invalid {
            do {
                _ = try Query(t.selector)
                accepted.append(t.name + "  <=  " + t.selector)
            } catch {
                // correctly rejected
            }
        }
        print("PROBE_ACCEPTED_COUNT=\(accepted.count)")
        for a in accepted { print("PROBE_ACCEPTED: " + a) }
    }
}
