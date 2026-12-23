// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mm",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "MMCore", targets: ["MMCore"]),
        .library(name: "MMGit", targets: ["MMGit"]),
    ],
    targets: [
        .target(name: "MMCore"),
        .target(name: "MMGit", dependencies: ["MMCore"]),
        .executableTarget(name: "mm-inspect", dependencies: ["MMGit"]),
        .target(name: "MMTestSupport", dependencies: ["MMGit"], path: "Tests/MMTestSupport"),
        .testTarget(name: "MMCoreTests", dependencies: ["MMCore"]),
        .testTarget(name: "MMGitTests", dependencies: ["MMCore", "MMGit", "MMTestSupport"]),
    ]
)
