import Foundation
import JSONPath
import XCTest

final class FailureDumpTests: XCTestCase {
    func testDumpFailures() {
        let failures = ConformanceRunner.run()
        let lines = failures.map { $0.name + "|" }
        let text = lines.joined(separator: "\n")
        let url = URL(fileURLWithPath: "/Users/agent/.hermes/profiles/geist/cache/scratch/actual_failures.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        print("TOTAL_FAILING=\(failures.count)")
    }
}
