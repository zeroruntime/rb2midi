// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DrumMonitor",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "drum-monitor", targets: ["DrumMonitor"]),
        .library(name: "DrumCore", targets: ["DrumCore"]),
        .library(name: "DrumRuntime", targets: ["DrumRuntime"])
    ],
    targets: [
        .target(name: "DrumCore"),
        .target(name: "DrumRuntime", dependencies: ["DrumCore"]),
        .executableTarget(name: "DrumMonitor", dependencies: ["DrumCore", "DrumRuntime"]),
        .testTarget(name: "DrumCoreTests", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumRuntimeTests", dependencies: ["DrumRuntime", "DrumCore"])
    ]
)
