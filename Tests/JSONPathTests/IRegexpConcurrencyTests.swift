import Foundation
import XCTest
@testable import JSONPath

/// The compiled-pattern cache is shared; using it from many threads at
/// once, with enough distinct patterns to force evictions, must give the
/// same answers as single-threaded use.
final class IRegexpConcurrencyTests: XCTestCase {
    func testConcurrentMatchingWithEviction() {
        // 600 patterns: more than the cache holds, so it is cleared while
        // other threads read it.
        let patterns = (0..<600).map { "x\($0)(a|b)*" }
        let failures = Failures()
        DispatchQueue.concurrentPerform(iterations: 8) { worker in
            for i in 0..<1500 {
                let k = (i * 7 + worker * 131) % patterns.count
                let subject = "x\(k)abab"
                if !IRegexp.fullMatch(subject, pattern: patterns[k])
                    || IRegexp.fullMatch(subject + "c", pattern: patterns[k])
                    || !IRegexp.search("--" + subject, pattern: patterns[k]) {
                    failures.add("\(worker)/\(i)")
                }
            }
        }
        XCTAssertEqual(failures.list, [])
    }
}

private final class Failures: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.lock(); items.append(s); lock.unlock() }
    var list: [String] { lock.lock(); defer { lock.unlock() }; return items }
}
