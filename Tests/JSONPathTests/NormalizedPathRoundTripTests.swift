import XCTest
@testable import JSONPath

/// M6 done-when: for 1,000 seeded random documents and queries, looking up
/// each result's normalized path gives back the same value.
final class NormalizedPathRoundTripTests: XCTestCase {

    // A deterministic RNG so the test is reproducible.
    private struct SplitMix64: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    // Member names that exercise the escaping rules.
    private let names = [
        "a", "b", "c", "x", "key", "name",
        "with space", "with'quote", "with\"quote", "back\\slash",
        "tab\tchar", "nl\nchar", "cr\rchar", "bs\u{08}char", "ff\u{0C}char",
        "del\u{7f}char", "ctrl\u{1f}char", "unicode☺",
    ]

    private func randomValue(_ rng: inout SplitMix64, depth: Int) -> JSONValue {
        let kinds: [Int] = [0, 1, 2, 3, 4, 5]
        switch Int(rng.next() % UInt64(kinds.count)) {
        case 0: return .null
        case 1: return .bool(rng.next() % 2 == 0)
        case 2: return .number(JSONNumber(.int(Int64(rng.next() % 1000) - 500)))
        case 3: return .string(names[Int(rng.next() % UInt64(names.count))])
        case 4:
            let n = Int(rng.next() % 4)
            var arr: [JSONValue] = []
            for _ in 0..<n { arr.append(randomValue(&rng, depth: depth + 1)) }
            return .array(arr)
        default:
            let n = Int(rng.next() % 4)
            // Sample distinct names so the object has unique member keys.
            var pool = names.shuffled(using: &rng)
            var members: [(String, JSONValue)] = []
            for _ in 0..<n {
                let key = pool.removeLast()
                members.append((key, randomValue(&rng, depth: depth + 1)))
            }
            return .object(members)
        }
    }

    private func randomQuery(_ rng: inout SplitMix64, doc: JSONValue) -> String {
        var q = "$"
        var current = doc
        let steps = 1 + Int(rng.next() % 4)
        for _ in 0..<steps {
            switch current {
            case .object(let members) where !members.isEmpty:
                let pick = Int(rng.next() % 3)
                switch pick {
                case 0:
                    let m = members[Int(rng.next() % UInt64(members.count))]
                    q += "['" + escapeForQuery(m.0) + "']"
                    current = m.1
                case 1:
                    q += "[*]"
                    current = members.first!.1
                default:
                    q += "..[*]"
                    current = members.first!.1
                }
            case .array(let arr) where !arr.isEmpty:
                let pick = Int(rng.next() % 3)
                switch pick {
                case 0:
                    let i = Int(rng.next() % UInt64(arr.count))
                    q += "[\(i)]"
                    current = arr[i]
                case 1:
                    q += "[*]"
                    current = arr.first!
                default:
                    let a = Int(rng.next() % UInt64(arr.count))
                    q += "[\(a):]"
                    current = arr.first!
                }
            default:
                // A scalar: no further selector can match, so stop.
                break
            }
        }
        return q
    }

    // Escape a name for use inside a query's single-quoted bracketed
    // selector (the query parser's own escaping).
    private func escapeForQuery(_ name: String) -> String {
        var s = ""
        for scalar in name.unicodeScalars {
            switch scalar.value {
            case 0x27: s += "\\'"
            case 0x5C: s += "\\\\"
            case 0x08: s += "\\b"
            case 0x0C: s += "\\f"
            case 0x0A: s += "\\n"
            case 0x0D: s += "\\r"
            case 0x09: s += "\\t"
            default:
                if scalar.value < 0x20 {
                    s += String(format: "\\u%04x", scalar.value)
                } else {
                    s.unicodeScalars.append(scalar)
                }
            }
        }
        return s
    }

    // Walk a document to the location named by a normalized path.
    private func lookup(_ doc: JSONValue, _ path: NormalizedPath) -> JSONValue? {
        var current = doc
        for step in path.steps {
            switch step {
            case .member(let name):
                guard case .object(let members) = current,
                      let hit = members.first(where: { $0.0 == name }) else {
                    return nil
                }
                current = hit.1
            case .index(let i):
                guard case .array(let arr) = current,
                      i >= 0, i < Int64(arr.count) else { return nil }
                current = arr[Int(i)]
            }
        }
        return current
    }

    func testRoundTrip1000Seeds() {
        var totalNodes = 0
        for seed in 0..<1000 {
            var rng = SplitMix64(state: UInt64(seed) &* 0x9E3779B97F4A7C15)
            let doc = randomValue(&rng, depth: 0)
            let queryText = randomQuery(&rng, doc: doc)
            guard let query = try? JSONPathQuery(queryText) else {
                XCTFail("seed \(seed): query '\(queryText)' did not parse")
                continue
            }
            guard let nodes = try? query.nodes(in: doc) else {
                XCTFail("seed \(seed): query '\(queryText)' failed on doc")
                continue
            }
            for (pathString, value) in nodes {
                totalNodes += 1
                guard let path = NormalizedPath(string: pathString) else {
                    XCTFail("seed \(seed): path '\(pathString)' did not parse")
                    continue
                }
                guard let found = lookup(doc, path) else {
                    XCTFail("seed \(seed): path '\(pathString)' not found in doc")
                    continue
                }
                if found != value {
                    XCTFail("seed \(seed): path '\(pathString)' gave \(found) but node had \(value)")
                }
            }
        }
        XCTAssertGreaterThan(totalNodes, 500, "round trip exercised too few nodes: \(totalNodes)")
    }
}
