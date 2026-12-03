// swift-tools-version:5.10

import PackageDescription

let package = Package(
    name: "JSONPath",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "JSONPath", targets: ["JSONPath"]),
        .executable(name: "jsonpath-benchmark", targets: ["Benchmark"]),
    ],
    targets: [
        .target(
            name: "JSONPath",
            path: "Sources/JSONPath"
        ),
        .executableTarget(
            name: "Benchmark",
            dependencies: ["JSONPath"],
            path: "Sources/Benchmark"
        ),
        .testTarget(
            name: "JSONPathTests",
            dependencies: ["JSONPath"],
            path: "Tests/JSONPathTests"
        ),
        .testTarget(
            name: "ConformanceTests",
            dependencies: ["JSONPath"],
            path: "Tests/Conformance",
            resources: [
                .copy("jsonpath-compliance-test-suite"),
            ]
        ),
    ]
)
