@testable import DrumCore
@testable import DrumRuntime
import Foundation
import IOKit
@testable import RB2MidiAppCore
import XCTest

struct FakeSendError: Error {}

/// Records MIDI sends and the close call, in order.
final class RecordingOutput: MIDIOutputPort {
    enum Entry: Equatable {
        case sent(ScheduledMIDIEvent)
        case closed
    }

    let outputName = "Recording"
    var log: [Entry] = []
    var failSends = false

    func send(_ event: ScheduledMIDIEvent) throws {
        if failSends { throw FakeSendError() }
        log.append(.sent(event))
    }

    func close() { log.append(.closed) }

    var sent: [ScheduledMIDIEvent] {
        log.compactMap { if case .sent(let event) = $0 { event } else { nil } }
    }
}

/// A session with the real `MIDIEngine` (scheduler, live updates, failure
/// handling) but scripted HID input and an injected clock.
final class FakeSession: PadSession {
    let engine: MIDIEngine
    let output: RecordingOutput
    var eventHandler: ((DrumSessionEvent) -> Void)?
    var startStatus: IOReturn = kIOReturnSuccess
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var presetUpdates: [DrumPreset] = []

    init(preset: DrumPreset, configuration: SessionConfiguration, output: RecordingOutput) throws {
        self.output = output
        engine = try MIDIEngine(preset: preset, output: output,
                                channel: configuration.channel, velocity: configuration.baseVelocity)
        engine.eventHandler = { [weak self] event in self?.eventHandler?(.midi(event)) }
    }

    func start() -> IOReturn {
        startCount += 1
        return startStatus
    }

    /// Mirrors `DrumSession.stop()`: silence, then close the output.
    func stop() {
        stopCount += 1
        guard stopCount == 1 else { return }
        engine.silenceAll()
        engine.close()
    }

    private(set) var reconfigureCount = 0

    func reconfigure(output newOutput: (any MIDIOutputPort)?, channel: Int, baseVelocity: Int) throws {
        reconfigureCount += 1
        try engine.reconfigure(output: newOutput, channel: channel, baseVelocity: baseVelocity)
    }

    func updatePreset(_ preset: DrumPreset) {
        presetUpdates.append(preset)
        engine.updatePreset(preset)
    }

    // Scripted input.
    func hit(_ pads: [DrumPad], at time: TimeInterval) {
        eventHandler?(.hid(.padsHit(pads)))
        for pad in pads { engine.hit(pad, at: time) }
    }

    func poll(at time: TimeInterval) { engine.poll(at: time) }

    func connect() {
        eventHandler?(.hid(.deviceConnected(product: "Harmonix Drum Controller", manufacturer: nil, status: kIOReturnSuccess)))
    }

    func disconnect() {
        engine.silenceAll()
        eventHandler?(.hid(.deviceDisconnected(status: kIOReturnSuccess)))
    }
}

struct FakeFactoryError: Error, CustomStringConvertible {
    var description: String { "fake output could not be created" }
}

final class FakeSessionFactory: PadSessionFactory {
    var destinations: [String] = []
    var makeError: Error?
    var makeOutputError: Error?
    private(set) var madeOutputs: [(selection: OutputSelection, output: RecordingOutput)] = []
    var startStatus: IOReturn = kIOReturnSuccess
    private(set) var sessions: [FakeSession] = []
    private(set) var configurations: [SessionConfiguration] = []

    var session: FakeSession? { sessions.last }

    func destinationNames() -> [String] { destinations }

    func makeOutput(_ selection: OutputSelection) throws -> any MIDIOutputPort {
        if let makeOutputError { throw makeOutputError }
        let output = RecordingOutput()
        madeOutputs.append((selection, output))
        return output
    }

    func makeSession(preset: DrumPreset, configuration: SessionConfiguration) throws -> PadSession {
        configurations.append(configuration)
        if let makeError { throw makeError }
        let session = try FakeSession(preset: preset, configuration: configuration, output: RecordingOutput())
        session.startStatus = startStatus
        sessions.append(session)
        return session
    }
}

@MainActor
final class FakeDialogs: AppDialogs {
    var unsavedAnswers: [UnsavedChangesChoice] = []
    var openURL: URL?
    var saveURL: URL?
    private(set) var unsavedPrompts: [String] = []
    private(set) var openPanels = 0
    private(set) var savePanels: [String] = []
    private(set) var errors: [String] = []

    func askToSaveChanges(documentName: String, action: String) -> UnsavedChangesChoice {
        unsavedPrompts.append(action)
        return unsavedAnswers.isEmpty ? .cancel : unsavedAnswers.removeFirst()
    }

    func chooseFileToOpen(startingIn directory: URL?) -> URL? {
        openPanels += 1
        return openURL
    }

    func chooseSaveLocation(suggestedName: String, startingIn directory: URL?) -> URL? {
        savePanels.append(suggestedName)
        return saveURL
    }

    func showError(title: String, message: String) {
        errors.append(title + ": " + message)
    }
}

/// Shared fixtures: isolated defaults suite, temp directory, fakes, deferred work queue.
@MainActor
class AppModelTestCase: XCTestCase {
    var suiteName = ""
    var defaults: UserDefaults!
    var preferences: AppPreferences!
    var tempDirectory: URL!
    var factory: FakeSessionFactory!
    var dialogs: FakeDialogs!
    var deferred: [() -> Void] = []

    static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    override func setUpWithError() throws {
        suiteName = "RB2MidiAppCoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        preferences = AppPreferences(defaults: defaults)
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        factory = FakeSessionFactory()
        dialogs = FakeDialogs()
        deferred = []
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    func makeModel(store: PresetStore = FilePresetStore()) -> AppModel {
        AppModel(services: AppModel.Services(sessionFactory: factory,
                                             store: store,
                                             preferences: preferences,
                                             dialogs: dialogs,
                                             deferWork: { [weak self] work in self?.deferred.append(work) }))
    }

    func runDeferred() {
        let work = deferred
        deferred = []
        work.forEach { $0() }
    }

    /// Copies a repository preset into the temp directory (originals are never written).
    /// An exact copy of a file in the repository root (e.g. a local preset).
    func copyOfRepoFile(_ name: String) throws -> URL {
        let destination = tempDirectory.appendingPathComponent(name)
        try FileManager.default.copyItem(at: Self.repoRoot.appendingPathComponent(name), to: destination)
        return destination
    }

    /// A preset named `name` in the temp directory, generated from the tracked
    /// defaults.xml with a different red note, so tests don't need personal presets.
    func copyOfRepoPreset(_ name: String) throws -> URL {
        let destination = tempDirectory.appendingPathComponent(name)
        try writePresetFixture(to: destination)
        return destination
    }

    func writePresetFixture(to url: URL) throws {
        var document = try PresetDocument.load(from: Self.repoRoot.appendingPathComponent("defaults.xml"))
        try document.setNote(84, for: .red)
        try document.write(to: url)
    }

    /// red=38 (1.0 s), yellow disabled with Note2=2, blue=40, green=42 at zero volume,
    /// plus an unsupported field that must survive saving.
    func writeTestPreset(named name: String = "test.xml") throws -> URL {
        func pad(_ tag: String, _ note: Int, volume: String = "1.000000", extra: String = "") -> String {
            """
              <\(tag)>
                <Note1 intValue="\(note)"/>
                <Note2 intValue="2"/>
                <NoteLength1 floatValue="0.600000"/>
                <NoteVolume1 floatValue="\(volume)"/>\(extra)
              </\(tag)>

            """
        }
        let xml = "<?xml version=\"1.0\"?>\n<!-- test preset -->\n<Settings>\n"
            + pad("RedPad", 38, extra: "\n    <Unsupported floatValue=\"0.123456\"/>")
            + pad("YellowPad", -1)
            + pad("BluePad", 40)
            + pad("GreenPad", 42, volume: "0.000000")
            + "  <KickPedal>\n    <Note1 intValue=\"36\"/>\n  </KickPedal>\n</Settings>\n"
        let url = tempDirectory.appendingPathComponent(name)
        try Data(xml.utf8).write(to: url)
        return url
    }

    func on(_ note: UInt8, _ velocity: UInt8, channel: UInt8 = 10) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: .noteOn, channel: channel, note: note, velocity: velocity)
    }

    func off(_ note: UInt8, channel: UInt8 = 10) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: .noteOff, channel: channel, note: note, velocity: 0)
    }
}
