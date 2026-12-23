import Foundation
import JSONPath
import XCTest

/// Seeded mutation fuzzing over the compliance suite's selectors and
/// documents. Nothing may trap; whatever parses and evaluates must give
/// result paths that resolve to the result values.
///
/// The suite run is small. For a long run set `JSONPATH_FUZZ_CASES` (and
/// optionally `JSONPATH_FUZZ_SEED`) and run this test in a release build.
final class FuzzTests: XCTestCase {
    struct RNG {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    }

    /// Fragments that tend to find edge cases when spliced in.
    static let fragments: [String] = [
        "\u{0663}", "\u{FF11}", "\\ud800", "\\udc00", "\\ud83d\\ude00", "\u{301}", "\u{FEFF}",
        "\u{2028}", "\u{10FFFF}", "1e999999", "-0", "123456789012345678901234567890",
        "9007199254740993", "-9007199254740992", "0.0000000000000000000001e-400",
        String(repeating: "[", count: 600), String(repeating: "(", count: 300),
        String(repeating: "{\"a\":", count: 600), "?@", "..", "[?", "]", "'", "\"", "\\",
        "match(@, '(a+)+$')", "search(@, '[\\\\p{L}-]{2,}')", "length(@)", "*", ":", "::-1",
    ]

    func testMutatedSuiteInputsDoNotTrap() throws {
        let env = ProcessInfo.processInfo.environment
        let cases = Int(env["JSONPATH_FUZZ_CASES"] ?? "") ?? 1000
        let seed = UInt64(env["JSONPATH_FUZZ_SEED"] ?? "") ?? 20_261_204
        var rng = RNG(state: seed)
        let suite = CTS.all
        let documents: [Data] = suite.compactMap { c in
            guard let d = c.document else { return nil }
            return try? JSONSerialization.data(withJSONObject: [d], options: [])
        }
        var parsedQueries = 0
        var parsedDocuments = 0
        for _ in 0..<cases {
            let base = suite[rng.below(suite.count)]
            let selector = mutate(Array(base.selector.utf8), &rng)
            let docBytes = mutate(Array(documents[rng.below(documents.count)]), &rng)
            let query = try? JSONPathQuery(String(decoding: selector, as: UTF8.self))
            let doc = try? JSONReader().parse(Data(docBytes))
            if query != nil { parsedQueries += 1 }
            if doc != nil { parsedDocuments += 1 }
            guard let query, let doc, let nodes = try? query.evaluate(in: doc) else { continue }
            for node in nodes.prefix(50) {
                XCTAssertEqual(node.path.value(in: doc), node.value, node.path.string)
            }
        }
        // The mutations must leave a useful share of inputs parseable.
        XCTAssertGreaterThan(parsedQueries, cases / 10)
        XCTAssertGreaterThan(parsedDocuments, cases / 10)
    }

    func mutate(_ input: [UInt8], _ rng: inout RNG) -> [UInt8] {
        var b = input
        for _ in 0..<(1 + rng.below(2)) {
            let at = b.isEmpty ? 0 : rng.below(b.count + 1)
            switch rng.below(9) {
            case 0 where !b.isEmpty: // bit flip
                let i = rng.below(b.count)
                b[i] ^= UInt8(1 << rng.below(8))
            case 1: // truncate
                b = Array(b.prefix(at))
            case 2 where !b.isEmpty: // duplicate a slice
                let start = rng.below(b.count)
                let end = min(b.count, start + 1 + rng.below(16))
                b.insert(contentsOf: b[start..<end], at: at)
            case 3, 4: // splice a fragment
                let f = Self.fragments[rng.below(Self.fragments.count)]
                b.insert(contentsOf: Array(f.utf8), at: at)
            default: // leave unchanged
                break
            }
        }
        return b
    }
}
