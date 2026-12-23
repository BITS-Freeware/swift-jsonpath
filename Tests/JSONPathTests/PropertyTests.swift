import XCTest
@testable import JSONPath

/// A small deterministic PRNG (SplitMix64) so property tests are
/// reproducible without Foundation randomness.
struct SplitMix64 {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A value in `0..<n` (`n` > 0).
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

/// Generates random JSON values with awkward strings and numbers.
struct ValueGenerator {
    var rng: SplitMix64

    /// Scalars that stress escaping, normalization and UTF-16 handling.
    static let scalars: [UInt32] = [
        0x61, 0x62, 0x41, 0x30, 0x20, 0x27, 0x22, 0x5C, 0x2F, 0x24, 0x5B, 0x5D, 0x2E,
        0x00, 0x01, 0x08, 0x09, 0x0A, 0x0C, 0x0D, 0x1F, 0x7F, 0x85,
        0xE9, 0x65, 0x301, 0x663, 0x2028, 0x2029, 0xFEFF, 0x1F600, 0x10FFFF,
    ]

    mutating func string() -> String {
        var s = String.UnicodeScalarView()
        for _ in 0..<rng.below(6) {
            s.append(Unicode.Scalar(Self.scalars[rng.below(Self.scalars.count)])!)
        }
        return String(s)
    }

    mutating func number() -> JSONNumber {
        switch rng.below(5) {
        case 0: return JSONNumber(.int(Int64(rng.below(2001)) - 1000))
        case 1:
            let limit: Int64 = 9_007_199_254_740_991
            return JSONNumber(.int(Int64(bitPattern: rng.next()) % limit))
        case 2: return JSONNumber(.double(Double(rng.below(1_000_000)) / 64 - 7000.5))
        case 3:
            // Random finite doubles over the whole exponent range.
            let d = Double(bitPattern: rng.next())
            return JSONNumber(.double(d.isFinite ? d : 1.5))
        default: return JSONNumber(.double([0.1, 1e-300, 5e-324, 1.7976931348623157e308, 1e21, -2.5][rng.below(6)]))
        }
    }

    /// A value; containers are likely near the root and absent below
    /// depth 4. `depth` -1 always gives a container.
    mutating func value(depth: Int = 0) -> JSONValue {
        let pick = depth < 0 ? 4 + rng.below(4) : rng.below(depth >= 4 ? 4 : 8)
        switch pick {
        case 0: return .null
        case 1: return .bool(rng.below(2) == 0)
        case 2: return .number(number())
        case 3: return .string(string())
        case 4, 5: return .array((0..<rng.below(5)).map { _ in value(depth: depth + 1) })
        default:
            var seen = Set<[UInt8]>()
            var members: [(String, JSONValue)] = []
            for _ in 0..<rng.below(5) {
                let name = string()
                guard seen.insert(Array(name.utf8)).inserted else { continue }
                members.append((name, value(depth: depth + 1)))
            }
            return .object(members)
        }
    }
}

final class PropertyTests: XCTestCase {
    func testSerializeParseRoundTrip() throws {
        var gen = ValueGenerator(rng: SplitMix64(seed: 0x5EED_0001))
        for i in 0..<1500 {
            let v = gen.value(depth: i % 2 == 0 ? -1 : 0)
            let text = JSONSerializer().data(for: v)
            let back = try JSONReader().parse(text)
            XCTAssertEqual(back, v, "case \(i): \(String(decoding: text, as: UTF8.self))")
            // Serializing again is stable.
            XCTAssertEqual(JSONSerializer().data(for: back), text, "case \(i)")
            XCTAssertEqual(back.hashValue, v.hashValue, "case \(i)")
        }
    }

    /// RFC 9535 2.7: every node `$..*` selects has a normalized path that
    /// parses back to itself, is a valid query selecting exactly that
    /// node, and resolves to the node's value. `$..*` selects each
    /// descendant exactly once.
    func testNormalizedPathsOfDescendantsAreExactQueries() throws {
        var gen = ValueGenerator(rng: SplitMix64(seed: 0x5EED_0002))
        let all = try JSONPathQuery("$..*")
        var total = 0
        for i in 0..<400 {
            let doc = gen.value(depth: -1)
            let nodes = try all.evaluate(in: doc)
            XCTAssertEqual(nodes.count, Self.descendantCount(doc), "case \(i)")
            total += nodes.count
            var seen = Set<[UInt8]>()
            for node in nodes {
                let text = node.path.string
                XCTAssertTrue(seen.insert(Array(text.utf8)).inserted, "duplicate \(text)")
                XCTAssertEqual(NormalizedPath(string: text), node.path, text)
                XCTAssertEqual(node.path.value(in: doc), node.value, text)
                let again = try JSONPathQuery(text).evaluate(in: doc)
                XCTAssertEqual(again.count, 1, text)
                XCTAssertEqual(again.first?.value, node.value, text)
                XCTAssertEqual(again.first?.path, node.path, text)
            }
        }
        // Guard against the generator degenerating into scalars.
        XCTAssertGreaterThan(total, 2000)
    }

    static func descendantCount(_ v: JSONValue) -> Int {
        switch v {
        case .array(let items): return items.reduce(items.count) { $0 + descendantCount($1) }
        case .object(let members): return members.reduce(members.count) { $0 + descendantCount($1.1) }
        default: return 0
        }
    }
}
