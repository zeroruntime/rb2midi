import Combine
import DrumCore
import DrumRuntime
import Foundation
import IOKit

/// Per-pad physical activity counters, kept separate from `AppModel` so hit
/// flashes only refresh the strips. Each decoded hit increments its pad's
/// counter, including disabled or silent pads.
@MainActor
public final class PadActivity: ObservableObject {
    @Published public private(set) var hitCounts: [DrumPad: Int] = [:]

    public init() {}

    public func count(for pad: DrumPad) -> Int { hitCounts[pad] ?? 0 }

    /// Records decoded physical hits (one increment per pad).
    public func record(_ pads: [DrumPad]) {
        guard !pads.isEmpty else { return }
        var counts = hitCounts
        for pad in pads { counts[pad, default: 0] += 1 }
        hitCounts = counts
    }
}

/// A preset that could not be reopened at launch. The user's file is never
/// replaced; an untitled defaults document is shown instead.
public struct RestoreIssue: Equatable, Sendable {
    public let path: String
    public let message: String

    public var fileName: String { URL(fileURLWithPath: path).lastPathComponent }
}

/// Main application state: the open preset document, selected pad, routing,
/// session lifecycle, and restored preferences. All edits go through the
/// lossless `PresetDocument`; a running session receives each changed preset.
@MainActor
public final class AppModel: ObservableObject {
    public struct Services {
        public var sessionFactory: PadSessionFactory
        public var store: PresetStore
        public var preferences: AppPreferences
        public var dialogs: AppDialogs
        /// Runs work after the current event; used to stop a failed session
        /// outside the MIDI/HID callback that reported the failure.
        public var deferWork: (@escaping () -> Void) -> Void

        public init(sessionFactory: PadSessionFactory,
                    store: PresetStore = FilePresetStore(),
                    preferences: AppPreferences,
                    dialogs: AppDialogs,
                    deferWork: @escaping (@escaping () -> Void) -> Void = AppModel.performOnMainRunLoop) {
            self.sessionFactory = sessionFactory
            self.store = store
            self.preferences = preferences
            self.dialogs = dialogs
            self.deferWork = deferWork
        }
    }

    @Published public private(set) var document: PresetDocument
    @Published public private(set) var documentURL: URL?
    @Published public private(set) var selectedPad: DrumPad
    @Published public private(set) var output: OutputSelection
    @Published public private(set) var channel: Int
    @Published public private(set) var baseVelocity: Int
    @Published public private(set) var destinationNames: [String]
    @Published public private(set) var sessionState: SessionState = .stopped
    @Published public private(set) var recentFiles: [URL]
    @Published public private(set) var restoreIssue: RestoreIssue?
    /// The last edit that the document refused (it is left unchanged).
    @Published public private(set) var editError: String?

    /// Closing the window hides it and keeps the session running in the menu bar.
    @Published public private(set) var keepRunningInMenuBar: Bool

    public let activity = PadActivity()
    /// Set once Quit/close was accepted and the session stopped.
    public private(set) var closeApproved = false

    private let services: Services
    private var session: PadSession?
    private var pendingStop: PadSession?
    private var connectedControllers = 0

    public init(services: Services) {
        self.services = services
        let prefs = services.preferences
        selectedPad = prefs.selectedPad
        output = prefs.output
        channel = prefs.channel
        baseVelocity = prefs.baseVelocity
        keepRunningInMenuBar = prefs.keepRunningInMenuBar
        recentFiles = prefs.recentFiles.map { URL(fileURLWithPath: $0) }
        destinationNames = services.sessionFactory.destinationNames()

        if let path = prefs.lastPresetPath {
            let url = URL(fileURLWithPath: path)
            do {
                document = try services.store.load(from: url)
                documentURL = url
            } catch {
                document = .newFromDefaults()
                documentURL = nil
                restoreIssue = RestoreIssue(path: path, message: Self.restoreMessage(path: path, error: error))
            }
        } else {
            document = .newFromDefaults()
        }
    }

    // MARK: Derived state

    public var preset: DrumPreset { document.preset }
    public var isRunning: Bool { session != nil }
    public var isDirty: Bool { document.hasUnsavedChanges }
    public var documentName: String { documentURL?.deletingPathExtension().lastPathComponent ?? "Untitled" }
    public var windowTitle: String { isDirty ? "\(documentName) \u{2014} Edited" : documentName }

    public var outputIsAvailable: Bool {
        switch output {
        case .virtualSource: true
        case .destination(let name): destinationNames.contains(name)
        }
    }

    public var outputLabel: String { Self.label(for: output, available: outputIsAvailable) }

    public static func label(for output: OutputSelection, available: Bool = true) -> String {
        switch output {
        case .virtualSource: "\(OutputSelection.virtualSourceName) (virtual source)"
        case .destination(let name): available ? "\(name) (destination)" : "\(name) (unavailable)"
        }
    }

    public var routingSummary: String { "\(outputLabel) \u{00B7} Ch \(channel) \u{00B7} Vel \(baseVelocity)" }

    public func note(for pad: DrumPad) -> Int? { preset[pad].note }
    public func volume(for pad: DrumPad) -> Double { preset[pad].noteVolume }
    public func lengthNormalized(for pad: DrumPad) -> Double { preset[pad].noteLengthNormalized }
    public func lengthSeconds(for pad: DrumPad) -> Double { LengthConversion.seconds(forNormalized: lengthNormalized(for: pad)) }
    /// The fixed MIDI velocity a hit sends, or `nil` when the pad is disabled or silent.
    public func velocity(for pad: DrumPad) -> Int? { preset[pad].midiVelocity(baseVelocity: baseVelocity) }

    public static func volumePercent(_ volume: Double) -> Int { Int((volume * 100).rounded()) }

    // MARK: Pad selection and edits (live while running)

    public func select(_ pad: DrumPad) {
        guard pad != selectedPad else { return }
        selectedPad = pad
        services.preferences.selectedPad = pad
    }

    /// `nil` disables the pad (`Note1=-1`).
    public func setNote(_ note: Int?, for pad: DrumPad) {
        edit { try $0.setNote(note, for: pad) }
    }

    /// Steps an enabled pad's note by semitones within 0...127. Disabled pads
    /// are re-enabled only by choosing a note.
    public func stepNote(by delta: Int, for pad: DrumPad) {
        guard let note = note(for: pad) else { return }
        setNote(NoteNaming.step(note, by: delta), for: pad)
    }

    public func setVolume(_ volume: Double, for pad: DrumPad) {
        guard volume.isFinite else { return }
        let clamped = min(1, max(0, volume))
        edit { try $0.setNoteVolume(clamped, for: pad) }
    }

    public func setLength(normalized length: Double, for pad: DrumPad) {
        guard length.isFinite else { return }
        let clamped = min(1, max(0, length))
        edit { try $0.setNoteLength(clamped, for: pad) }
    }

    /// Sets the length from a displayed duration. Entering the value already
    /// shown (to the millisecond) changes nothing, so display rounding never
    /// dirties the document. Returns false for invalid input.
    @discardableResult
    public func setLength(seconds: Double, for pad: DrumPad) -> Bool {
        guard let normalized = LengthConversion.normalized(forSeconds: seconds) else { return false }
        let shownMilliseconds = (lengthSeconds(for: pad) * 1000).rounded()
        let clampedSeconds = min(LengthConversion.maximumSeconds, max(LengthConversion.minimumSeconds, seconds))
        guard (clampedSeconds * 1000).rounded() != shownMilliseconds else { return true }
        setLength(normalized: normalized, for: pad)
        return true
    }

    public func dismissEditError() { editError = nil }

    private func edit(_ change: (inout PresetDocument) throws -> Void) {
        var updated = document
        do {
            try change(&updated)
        } catch {
            editError = Self.describe(error)
            return
        }
        guard updated != document else { return }
        let presetChanged = updated.preset != document.preset
        document = updated
        editError = nil
        if presetChanged { session?.updatePreset(updated.preset) }
    }

    // MARK: Routing (live while running)

    public func setOutput(_ selection: OutputSelection) {
        guard selection != output else { return }
        guard session != nil else {
            output = selection
            services.preferences.output = selection
            return
        }
        guard applyLive(output: selection, channel: channel, velocity: baseVelocity) else { return }
        output = selection
        services.preferences.output = selection
    }

    public func setChannel(_ value: Int) {
        guard (1...16).contains(value), value != channel else { return }
        if session != nil {
            guard applyLive(output: nil, channel: value, velocity: baseVelocity) else { return }
        }
        channel = value
        services.preferences.channel = value
    }

    public func setBaseVelocity(_ value: Int) {
        let clamped = min(127, max(1, value))
        guard clamped != baseVelocity else { return }
        if session != nil {
            guard applyLive(output: nil, channel: channel, velocity: clamped) else { return }
        }
        baseVelocity = clamped
        services.preferences.baseVelocity = clamped
    }

    /// Reconfigures the running session. A new output is created first; on any
    /// failure the previous selection, output and session stay untouched.
    /// Returns true when the change may be committed.
    private func applyLive(output selection: OutputSelection?, channel: Int, velocity: Int) -> Bool {
        guard let running = session else { return true }
        var newOutput: (any MIDIOutputPort)?
        if let selection {
            do {
                newOutput = try services.sessionFactory.makeOutput(selection)
            } catch {
                services.dialogs.showError(title: "Could not change MIDI output",
                                           message: Self.describe(error))
                return false
            }
        }
        do {
            try running.reconfigure(output: newOutput, channel: channel, baseVelocity: velocity)
        } catch {
            newOutput?.close()
            services.dialogs.showError(title: "Could not change MIDI settings",
                                       message: Self.describe(error))
            return false
        }
        // If the engine reported an output failure the session is already
        // failing (error state, deferred stop); the new settings are still the
        // user's choice for the next start.
        return true
    }

    public func refreshDestinations() {
        destinationNames = services.sessionFactory.destinationNames()
    }

    // MARK: Session

    /// Creates and starts a session. Failures leave the app stopped with an
    /// error state; nothing is substituted for an unavailable destination.
    public func start() {
        guard session == nil, !closeApproved else { return }
        flushPendingStop()
        if case .destination(let name) = output {
            refreshDestinations()
            guard destinationNames.contains(name) else {
                sessionState = .outputError(SessionFactoryError.destinationUnavailable(name).description)
                return
            }
        }

        let configuration = SessionConfiguration(output: output, channel: channel, baseVelocity: baseVelocity)
        let newSession: PadSession
        do {
            newSession = try services.sessionFactory.makeSession(preset: preset, configuration: configuration)
        } catch {
            sessionState = .outputError("Could not open MIDI output: \(Self.describe(error))")
            return
        }

        connectedControllers = 0
        session = newSession
        sessionState = .listening
        newSession.eventHandler = { [weak self, weak newSession] event in
            // Sessions deliver events on the main thread.
            MainActor.assumeIsolated {
                guard let self, let newSession, self.session === newSession else { return }
                self.handle(event)
            }
        }

        let status = newSession.start()
        guard status == kIOReturnSuccess else {
            session = nil
            newSession.stop()
            sessionState = status == kIOReturnNotPermitted ? .accessDenied : .inputError(status)
            return
        }
    }

    /// Ordered stop: silence notes, close input, close output.
    public func stop() {
        flushPendingStop()
        guard let current = session else { return }
        session = nil
        current.stop()
        connectedControllers = 0
        sessionState = .stopped
    }

    /// Clears a stopped error state (the session is already stopped).
    public func dismissSessionError() {
        guard session == nil, sessionState.isError else { return }
        sessionState = .stopped
    }

    private func handle(_ event: DrumSessionEvent) {
        switch event {
        case .hid(.deviceConnected):
            connectedControllers += 1
            sessionState = .controllerConnected
        case .hid(.deviceDisconnected):
            connectedControllers = max(0, connectedControllers - 1)
            if connectedControllers == 0 { sessionState = .controllerDisconnected }
        case .hid(.padsHit(let pads)):
            activity.record(pads)
        case .midi(.outputFailed(let error)):
            failSession(with: error)
        default:
            break
        }
    }

    /// Shows the error immediately and stops the session after the callback
    /// that reported the failure returns. The edited document is kept.
    private func failSession(with error: Error) {
        guard let failed = session else { return }
        session = nil
        connectedControllers = 0
        sessionState = .outputError("MIDI output failed: \(Self.describe(error)). The session stopped; press Start to try again.")
        pendingStop = failed
        services.deferWork { [weak self] in
            failed.stop()
            if self?.pendingStop === failed { self?.pendingStop = nil }
        }
    }

    private func flushPendingStop() {
        guard let pending = pendingStop else { return }
        pendingStop = nil
        pending.stop()
    }

    // MARK: Documents

    private var directoryHint: URL? {
        if let documentURL { return documentURL.deletingLastPathComponent() }
        if let path = services.preferences.lastPresetPath {
            return URL(fileURLWithPath: path).deletingLastPathComponent()
        }
        return nil
    }

    /// Replaces the document with the defaults template after resolving unsaved changes.
    @discardableResult
    public func newDocument() -> Bool {
        guard resolveUnsavedChanges(action: "creating a new preset") else { return false }
        document = .newFromDefaults()
        documentURL = nil
        editError = nil
        restoreIssue = nil
        session?.updatePreset(document.preset)
        return true
    }

    @discardableResult
    public func openDocument() -> Bool {
        guard let url = services.dialogs.chooseFileToOpen(startingIn: directoryHint) else { return false }
        return open(url)
    }

    /// Loads first, so a failed load or a cancelled prompt leaves the current document intact.
    @discardableResult
    public func open(_ url: URL) -> Bool {
        var loaded: PresetDocument
        do {
            loaded = try services.store.load(from: url)
        } catch {
            services.dialogs.showError(title: "Could not open \u{201C}\(url.lastPathComponent)\u{201D}",
                                       message: Self.describe(error))
            return false
        }
        let wasDirty = document.hasUnsavedChanges
        guard resolveUnsavedChanges(action: "opening another preset") else { return false }
        if wasDirty {
            // A Save in the prompt may have written this very file; reload so
            // the window shows what is on disk, not the pre-save copy.
            do {
                loaded = try services.store.load(from: url)
            } catch {
                services.dialogs.showError(title: "Could not open \u{201C}\(url.lastPathComponent)\u{201D}",
                                           message: Self.describe(error))
                return false
            }
        }
        document = loaded
        documentURL = url
        editError = nil
        restoreIssue = nil
        remember(url)
        session?.updatePreset(document.preset)
        return true
    }

    /// Retries the preset that failed to reopen at launch.
    @discardableResult
    public func retryRestore() -> Bool {
        guard let issue = restoreIssue else { return false }
        let url = URL(fileURLWithPath: issue.path)
        do {
            var loaded = try services.store.load(from: url)
            let wasDirty = document.hasUnsavedChanges
            guard resolveUnsavedChanges(action: "reopening \u{201C}\(issue.fileName)\u{201D}") else { return false }
            if wasDirty { loaded = try services.store.load(from: url) } // see open(_:)
            document = loaded
            documentURL = url
            restoreIssue = nil
            remember(url)
            session?.updatePreset(document.preset)
            return true
        } catch {
            restoreIssue = RestoreIssue(path: issue.path, message: Self.restoreMessage(path: issue.path, error: error))
            return false
        }
    }

    public func dismissRestoreIssue() { restoreIssue = nil }

    @discardableResult
    public func save() -> Bool {
        guard let url = documentURL else { return saveAs() }
        return write(to: url)
    }

    @discardableResult
    public func saveAs() -> Bool {
        guard let url = services.dialogs.chooseSaveLocation(suggestedName: "\(documentName).xml",
                                                            startingIn: directoryHint) else { return false }
        return write(to: url)
    }

    private func write(to url: URL) -> Bool {
        var saved = document
        do {
            try services.store.save(&saved, to: url)
        } catch {
            services.dialogs.showError(title: "Could not save \u{201C}\(url.lastPathComponent)\u{201D}",
                                       message: Self.describe(error) + "\nYour changes are still open and unsaved.")
            return false
        }
        document = saved
        documentURL = url
        remember(url)
        return true
    }

    public func clearRecentFiles() {
        services.preferences.recentFiles = []
        recentFiles = []
    }

    private func remember(_ url: URL) {
        services.preferences.lastPresetPath = url.path
        services.preferences.noteRecent(url.path)
        recentFiles = services.preferences.recentFiles.map { URL(fileURLWithPath: $0) }
    }

    /// Save / Discard / Cancel. Returns true when the caller may proceed.
    private func resolveUnsavedChanges(action: String) -> Bool {
        guard isDirty else { return true }
        switch services.dialogs.askToSaveChanges(documentName: documentName, action: action) {
        case .save: return save()
        case .discard: return true
        case .cancel: return false
        }
    }

    #if DEBUG
    /// Development snapshots only: shows a stopped state without a session.
    public func debugSetState(_ state: SessionState) {
        guard session == nil, !state.isRunning else { return }
        sessionState = state
    }
    #endif

    // MARK: Quit / close

    public func setKeepRunningInMenuBar(_ value: Bool) {
        keepRunningInMenuBar = value
        services.preferences.keepRunningInMenuBar = value
    }

    /// Resolves unsaved changes, then performs the ordered stop. Returns false
    /// (leaving the document and session untouched) when the user cancels.
    public func prepareToQuit() -> Bool {
        if closeApproved { return true }
        guard resolveUnsavedChanges(action: "quitting") else { return false }
        stop()
        closeApproved = true
        return true
    }

    /// Runs `work` on the main run loop in common modes, so it also runs
    /// while menus are tracking or a modal dialog is open.
    public nonisolated static func performOnMainRunLoop(_ work: @escaping () -> Void) {
        let runLoop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(runLoop)
    }

    static func restoreMessage(path: String, error: Error) -> String {
        FileManager.default.fileExists(atPath: path) ? describe(error) : "the file was not found."
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case let error as PresetError: return error.description
        case let error as PresetDocumentError: return error.description
        case let error as SessionFactoryError: return error.description
        case let error as CoreMIDIOutputError: return error.description
        case let error as NoteSchedulerError: return error.description
        default:
            if error is LocalizedError || error is CocoaError || type(of: error) is NSError.Type {
                return error.localizedDescription
            }
            return String(describing: error)
        }
    }
}
