// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Airoid",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "AiroidCore"),
        .executableTarget(name: "Airoid", dependencies: ["AiroidCore"]),
        .testTarget(name: "AiroidCoreTests", dependencies: ["AiroidCore"]),
    ]
)
