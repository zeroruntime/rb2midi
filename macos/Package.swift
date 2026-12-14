// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DrumMonitor",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "drum-monitor", targets: ["DrumMonitor"]),
        .library(name: "DrumCore", targets: ["DrumCore"])
    ],
    targets: [
        .target(name: "DrumCore"),
        .executableTarget(name: "DrumMonitor", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumCoreTests", dependencies: ["DrumCore"])
    ]
)
