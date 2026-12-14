// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DrumMonitor",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "drum-monitor", targets: ["DrumMonitor"]),
        .executable(name: "RB2Midi", targets: ["RB2Midi"]),
        .library(name: "DrumCore", targets: ["DrumCore"]),
        .library(name: "DrumRuntime", targets: ["DrumRuntime"]),
        .library(name: "RB2MidiAppCore", targets: ["RB2MidiAppCore"])
    ],
    targets: [
        .target(name: "DrumCore"),
        .target(name: "DrumRuntime", dependencies: ["DrumCore"]),
        .target(name: "RB2MidiAppCore", dependencies: ["DrumCore", "DrumRuntime"]),
        .executableTarget(name: "DrumMonitor", dependencies: ["DrumCore", "DrumRuntime"]),
        .executableTarget(
            name: "RB2Midi",
            dependencies: ["RB2MidiAppCore", "DrumCore", "DrumRuntime"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "DrumCoreTests", dependencies: ["DrumCore"]),
        .testTarget(name: "DrumRuntimeTests", dependencies: ["DrumRuntime", "DrumCore"]),
        .testTarget(name: "RB2MidiAppCoreTests", dependencies: ["RB2MidiAppCore", "DrumRuntime", "DrumCore"])
    ]
)
