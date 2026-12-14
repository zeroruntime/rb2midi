import DrumCore
import DrumRuntime
import Foundation
import IOKit

/// Where MIDI goes: the default virtual source or one existing destination,
/// identified by its exact CoreMIDI name.
public enum OutputSelection: Equatable, Hashable, Sendable {
    case virtualSource
    case destination(String)

    public static let virtualSourceName = "RB2MIDI"

    /// Stable preference encoding.
    public var storageValue: String {
        switch self {
        case .virtualSource: "virtual"
        case .destination(let name): "destination:" + name
        }
    }

    public init?(storageValue: String) {
        if storageValue == "virtual" {
            self = .virtualSource
        } else if storageValue.hasPrefix("destination:") {
            let name = String(storageValue.dropFirst("destination:".count))
            guard !name.isEmpty else { return nil }
            self = .destination(name)
        } else {
            return nil
        }
    }
}

public struct SessionConfiguration: Equatable, Sendable {
    public let output: OutputSelection
    public let channel: Int
    public let baseVelocity: Int

    public init(output: OutputSelection, channel: Int, baseVelocity: Int) {
        self.output = output
        self.channel = channel
        self.baseVelocity = baseVelocity
    }
}

/// The subset of `DrumSession` the app drives. Main-thread confined.
public protocol PadSession: AnyObject {
    var eventHandler: ((DrumSessionEvent) -> Void)? { get set }
    func start() -> IOReturn
    /// Ordered, idempotent: silence notes, close input, close output.
    func stop()
    func updatePreset(_ preset: DrumPreset)
    /// Live routing change. The caller keeps ownership of `output` when this throws.
    func reconfigure(output: (any MIDIOutputPort)?, channel: Int, baseVelocity: Int) throws
}

extension DrumSession: PadSession {}

public protocol PadSessionFactory {
    /// Names of the currently available MIDI destinations.
    func destinationNames() -> [String]
    /// Opens an output for the selection. Throws when it cannot be opened.
    func makeOutput(_ selection: OutputSelection) throws -> any MIDIOutputPort
    /// Creates (but does not start) a session. Throws when the output cannot be opened.
    func makeSession(preset: DrumPreset, configuration: SessionConfiguration) throws -> PadSession
}

public enum SessionFactoryError: Error, CustomStringConvertible, Equatable {
    case destinationUnavailable(String)
    case destinationAmbiguous(String, Int)

    public var description: String {
        switch self {
        case .destinationUnavailable(let name):
            "MIDI destination \u{201C}\(name)\u{201D} is not available. Reconnect it or choose another output."
        case .destinationAmbiguous(let name, let count):
            "\(count) MIDI destinations are named \u{201C}\(name)\u{201D}; RB2Midi cannot tell them apart."
        }
    }
}

/// Production factory: CoreMIDI output + `MIDIEngine` + `DrumSession`.
public struct LiveSessionFactory: PadSessionFactory {
    private let clock: () -> TimeInterval

    public init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    public func destinationNames() -> [String] {
        CoreMIDIOutput.destinations().map(\.name)
    }

    public func makeOutput(_ selection: OutputSelection) throws -> any MIDIOutputPort {
        switch selection {
        case .virtualSource:
            return try CoreMIDIOutput(virtualSourceNamed: OutputSelection.virtualSourceName)
        case .destination(let name):
            let matches = CoreMIDIOutput.destinations().filter { $0.name == name }
            guard let destination = matches.first else { throw SessionFactoryError.destinationUnavailable(name) }
            guard matches.count == 1 else { throw SessionFactoryError.destinationAmbiguous(name, matches.count) }
            return try CoreMIDIOutput(destination: destination)
        }
    }

    public func makeSession(preset: DrumPreset, configuration: SessionConfiguration) throws -> PadSession {
        let output = try makeOutput(configuration.output)
        do {
            let engine = try MIDIEngine(preset: preset,
                                        output: output,
                                        channel: configuration.channel,
                                        velocity: configuration.baseVelocity)
            return DrumSession(engine: engine, clock: clock)
        } catch {
            output.close()
            throw error
        }
    }
}

/// Reads and writes preset documents. Production uses `PresetDocument`'s own
/// load and atomic write; tests may inject failures.
public protocol PresetStore {
    func load(from url: URL) throws -> PresetDocument
    func save(_ document: inout PresetDocument, to url: URL) throws
}

public struct FilePresetStore: PresetStore {
    public init() {}
    public func load(from url: URL) throws -> PresetDocument { try PresetDocument.load(from: url) }
    public func save(_ document: inout PresetDocument, to url: URL) throws { try document.write(to: url) }
}

public enum UnsavedChangesChoice: Equatable, Sendable {
    case save
    case discard
    case cancel
}

/// Modal interactions, injected so tests can script them.
@MainActor
public protocol AppDialogs: AnyObject {
    func askToSaveChanges(documentName: String, action: String) -> UnsavedChangesChoice
    func chooseFileToOpen(startingIn directory: URL?) -> URL?
    func chooseSaveLocation(suggestedName: String, startingIn directory: URL?) -> URL?
    func showError(title: String, message: String)
}
