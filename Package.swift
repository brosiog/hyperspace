// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HyperSpace",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "HyperSpace", targets: ["HyperSpace"])],
    targets: [
        .executableTarget(name: "HyperSpace", path: "Sources/HyperSpace"),
        .testTarget(name: "HyperSpaceTests", dependencies: ["HyperSpace"], path: "Tests/HyperSpaceTests")
    ]
)
