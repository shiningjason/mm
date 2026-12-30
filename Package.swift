// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mm",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "MMCore", targets: ["MMCore"]),
        .library(name: "MMClient", targets: ["MMClient"]),
        .library(name: "MMHost", targets: ["MMHost"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.26.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.0.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.5.0"),
    ],
    targets: [
        .target(name: "MMCore"),
        .target(name: "MMClient", dependencies: ["MMCore"]),
        .target(name: "MMGit", dependencies: ["MMCore"]),
        .target(
            name: "MMServer",
            dependencies: [
                "MMCore", "MMGit",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log"),
            ]),
        .target(name: "MMHost", dependencies: ["MMCore", "MMServer"]),
        .executableTarget(name: "mm-inspect", dependencies: ["MMGit"]),
        .executableTarget(name: "mm-serve", dependencies: ["MMCore", "MMServer"]),
        .target(name: "MMTestSupport", dependencies: ["MMGit"], path: "Tests/MMTestSupport"),
        .testTarget(name: "MMCoreTests", dependencies: ["MMCore"]),
        .testTarget(name: "MMGitTests", dependencies: ["MMCore", "MMGit", "MMTestSupport"]),
        .testTarget(
            name: "ScenarioTests",
            dependencies: [
                "MMClient", "MMCore", "MMHost", "MMServer", "MMTestSupport",
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdTesting", package: "hummingbird"),
            ]),
    ]
)
