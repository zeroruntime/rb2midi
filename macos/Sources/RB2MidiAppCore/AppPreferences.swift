import DrumCore
import Foundation

/// App preferences, kept in UserDefaults and separate from the legacy XML.
public struct AppPreferences {
    public static let defaultChannel = 10
    public static let defaultBaseVelocity = 100
    public static let maximumRecentFiles = 10

    enum Key {
        static let lastPresetPath = "RB2Midi.lastPresetPath"
        static let output = "RB2Midi.output"
        static let channel = "RB2Midi.channel"
        static let baseVelocity = "RB2Midi.baseVelocity"
        static let selectedPad = "RB2Midi.selectedPad"
        static let recentFiles = "RB2Midi.recentFiles"
        static let keepRunningInMenuBar = "RB2Midi.keepRunningInMenuBar"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var lastPresetPath: String? {
        get { defaults.string(forKey: Key.lastPresetPath) }
        nonmutating set { defaults.set(newValue, forKey: Key.lastPresetPath) }
    }

    public var output: OutputSelection {
        get { defaults.string(forKey: Key.output).flatMap(OutputSelection.init(storageValue:)) ?? .virtualSource }
        nonmutating set { defaults.set(newValue.storageValue, forKey: Key.output) }
    }

    public var channel: Int {
        get {
            let value = defaults.integer(forKey: Key.channel)
            return (1...16).contains(value) ? value : Self.defaultChannel
        }
        nonmutating set { defaults.set(newValue, forKey: Key.channel) }
    }

    public var baseVelocity: Int {
        get {
            let value = defaults.integer(forKey: Key.baseVelocity)
            return (1...127).contains(value) ? value : Self.defaultBaseVelocity
        }
        nonmutating set { defaults.set(newValue, forKey: Key.baseVelocity) }
    }

    public var selectedPad: DrumPad {
        get { defaults.string(forKey: Key.selectedPad).flatMap(DrumPad.init(rawValue:)) ?? .red }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.selectedPad) }
    }

    /// Whether closing the window keeps the app running in the menu bar. Defaults to true.
    public var keepRunningInMenuBar: Bool {
        get { defaults.object(forKey: Key.keepRunningInMenuBar) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.keepRunningInMenuBar) }
    }

    /// Most recent first; paths only, no file access.
    public var recentFiles: [String] {
        get { Array((defaults.stringArray(forKey: Key.recentFiles) ?? []).prefix(Self.maximumRecentFiles)) }
        nonmutating set { defaults.set(Array(newValue.prefix(Self.maximumRecentFiles)), forKey: Key.recentFiles) }
    }

    /// Moves `path` to the front, removing duplicates.
    public func noteRecent(_ path: String) {
        recentFiles = [path] + recentFiles.filter { $0 != path }
    }
}
