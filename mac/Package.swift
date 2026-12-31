// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Airoid",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CSpeex", exclude: ["COPYING", "README.md"],
                cSettings: [.define("HAVE_CONFIG_H"), .headerSearchPath(".")]),
        .target(name: "AiroidCore", dependencies: ["CSpeex"]),
        .executableTarget(name: "Airoid", dependencies: ["AiroidCore"]),
        .testTarget(name: "AiroidCoreTests", dependencies: ["AiroidCore"]),
    ]
)
