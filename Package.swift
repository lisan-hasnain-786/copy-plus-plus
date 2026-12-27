// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CopyPlusPlus",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "CopyPlusPlus", path: "Sources/CopyPlusPlus"),
        .testTarget(name: "CopyPlusPlusTests", dependencies: ["CopyPlusPlus"], path: "Tests/CopyPlusPlusTests")
    ]
)
