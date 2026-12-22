// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TunnelApp",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TunnelCore"),
        .executableTarget(name: "TunnelApp", dependencies: ["TunnelCore"]),
        .testTarget(name: "TunnelCoreTests", dependencies: ["TunnelCore"]),
    ]
)
