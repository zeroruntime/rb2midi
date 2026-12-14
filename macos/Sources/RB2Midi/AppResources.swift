import Foundation

/// Locates bundled resources without touching SwiftPM's generated
/// `Bundle.module`, whose accessor calls `fatalError` when its bundle is
/// missing (as it is inside the packaged .app). Returns nil instead.
enum AppResources {
    private static let swiftPMBundleName = "RB2Midi_RB2Midi.bundle"

    static func url(forResource name: String, withExtension ext: String) -> URL? {
        // 1. Packaged app: Contents/Resources.
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        // 2. `swift run`: the SwiftPM resource bundle sits next to the executable.
        var directories = [Bundle.main.bundleURL]
        if let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent() {
            directories.append(executableDirectory)
        }
        for directory in directories {
            let candidate = directory.appendingPathComponent(swiftPMBundleName)
            if let bundle = Bundle(url: candidate),
               let url = bundle.url(forResource: name, withExtension: ext) {
                return url
            }
        }
        return nil
    }
}
