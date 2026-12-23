// Benchmark: 10 typical queries, each run 10,000 times over a 1 MB
// document. One query is a descendant query and one is a filter with
// `match`. Results are printed as a markdown table for docs/PERF.md.
//
// The document is generated deterministically (fixed seed) so runs are
// comparable.

import Foundation
import JSONPath

// MARK: - Document generation

/// Builds a JSON document of roughly the target size.
func makeDocument(targetBytes: Int) -> JSONValue {
    var rng = SplitMix64(seed: 0x5EED)
    var items: [JSONValue] = []
    var total = 0
    while total < targetBytes {
        let id = items.count
        let name = "product-\(id)"
        let price = Double(Int(rng.next() % 100_000)) / 10.0
        let stock = Int(rng.next() % 500)
        let tag = ["alpha", "beta", "gamma", "delta"][Int(rng.next() % 4)]
        let score = Double(Int(rng.next() % 1000)) / 10.0
        let active = rng.next() % 2 == 0
        let region = ["north", "south", "east", "west"][Int(rng.next() % 4)]
        let item: JSONValue = .object([
            ("id", .number(.init(.int(Int64(id))))),
            ("name", .string(name)),
            ("price", .number(.init(.double(price)))),
            ("stock", .number(.init(.int(Int64(stock))))),
            ("tag", .string(tag)),
            ("score", .number(.init(.double(score)))),
            ("active", .bool(active)),
            ("region", .string(region)),
        ])
        items.append(item)
        total += 120 // approximate serialized size per item
    }
    return .object([
        ("catalog", .object([
            ("items", .array(items)),
            ("meta", .object([
                ("generated", .string("benchmark")),
                ("count", .number(.init(.int(Int64(items.count))))),
            ])),
        ])),
    ])
}

/// A small deterministic PRNG so the document is reproducible.
struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

// MARK: - Queries

/// The 10 benchmark queries.
let benchmarkQueries: [(name: String, source: String)] = [
    ("root", "$"),
    ("child", "$.catalog"),
    ("nested child", "$.catalog.meta.count"),
    ("array index", "$.catalog.items[0].name"),
    ("slice", "$.catalog.items[0:5]"),
    ("wildcard", "$.catalog.items[*].id"),
    ("descendant", "$..region"),
    ("filter comparison", "$.catalog.items[?(@.stock > 400)]"),
    ("filter match", "$.catalog.items[?match(@.tag, 'a.*')]"),
    ("filter logical", "$.catalog.items[?(@.active && @.score > 50)]"),
]

// MARK: - Run

/// The iteration count, overridable from the command line so CI can run a
/// fast smoke test. Defaults to the full 10,000-iteration measurement.
func iterationCount() -> Int {
    let args = CommandLine.arguments
    guard args.count > 1, let n = Int32(args[1]), n > 0 else { return 10_000 }
    return Int(n)
}

do {
    let document = makeDocument(targetBytes: 1_000_000)
    let serialized = JSONSerializer().data(for: document)
    let sizeKB = serialized.count / 1024
    let iterations = iterationCount()

    print("Document: \(sizeKB) KiB, \(iterations) iterations per query")
    print("| Query | Time (ms) | Results |")
    print("|---|---:|---:|")

    for query in benchmarkQueries {
        let parsed = try JSONPathQuery(query.source)
        // Warm up once so the first timed run is not cold.
        _ = try parsed.evaluate(in: document)
        let start = Date()
        var lastCount = 0
        for _ in 0..<iterations {
            lastCount = try parsed.evaluate(in: document).count
        }
        let elapsed = Date().timeIntervalSince(start) * 1000
        print("| `\(query.source)` | \(String(format: "%.1f", elapsed)) | \(lastCount) |")
    }
} catch {
    FileHandle.standardError.write(Data("benchmark failed: \(error)\n".utf8))
    exit(1)
}
