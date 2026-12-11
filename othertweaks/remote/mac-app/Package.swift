// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZirconRC",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "ZirconRC", path: "Sources/ZirconRC"),
        .executableTarget(name: "zai", path: "Sources/zai"),
        .testTarget(name: "ZirconRCTests", dependencies: ["ZirconRC"], path: "Tests"),
    ],
    swiftLanguageModes: [.v5]
)
