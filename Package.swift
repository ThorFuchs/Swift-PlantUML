// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Swift-PlantUML",
    // Swift-GraphViz and Swift-VectorKit link Rust bridges that support macOS and iOS.
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "PlantUML", targets: ["PlantUML"]),
    ],
    dependencies: [
        // TODO: the first Swift-DiagramKit release with WebNotebook, before this is merged.
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", branch: "claude/project-thread-skdj3g"),
        .package(url: "https://github.com/ThorFuchs/Swift-GraphViz.git", from: "0.1.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.1.0"),
    ],
    targets: [
        .target(
            name: "PlantUML",
            dependencies: [
                .product(name: "GraphViz", package: "Swift-GraphViz"),
                .product(name: "VectorKit", package: "Swift-VectorKit"),
                .product(name: "DiagramKitWeb", package: "Swift-DiagramKit"),
            ],
            resources: [.copy("Resources/prelude.js"), .copy("Resources/host.js"), .copy("Resources/plantuml"), .copy("Resources/fonts")]
        ),
        .testTarget(name: "PlantUMLTests", dependencies: ["PlantUML"]),
    ],
    swiftLanguageModes: [.v6]
)
