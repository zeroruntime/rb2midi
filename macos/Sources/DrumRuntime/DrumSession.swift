import DrumCore
import Foundation
import IOKit.hid

public enum DrumSessionEvent {
    case hid(DrumHIDEvent)
    case midi(MIDIEngineEvent)
    /// Emitted once by `stop()`, after the HID manager closes.
    case captureSummary(DrumHIDSummary)
}

/// One capture session: HID input plus, in MIDI mode, a `MIDIEngine` that owns
/// the output. Main-thread confined and single-use: `start()` once, then
/// `stop()` (idempotent) from any path. The owner keeps the run loop running;
/// MIDI note-offs are polled by a timer on that run loop.
public final class DrumSession {
    public static let defaultPollInterval: TimeInterval = 0.005

    public let engine: MIDIEngine?
    public var eventHandler: ((DrumSessionEvent) -> Void)?
    /// True once `stop()` ran or the engine reported its first output failure.
    /// Run-loop owners should exit and call `stop()` when this becomes true.
    public private(set) var stopRequested = false
    public private(set) var isStopped = false

    private let hid: DrumHIDInput
    private let clock: () -> TimeInterval
    private let pollInterval: TimeInterval
    private var hasStarted = false
    private(set) var pollTimer: Timer?

    public init(engine: MIDIEngine?,
                clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                pollInterval: TimeInterval = DrumSession.defaultPollInterval) {
        self.engine = engine
        self.clock = clock
        self.pollInterval = pollInterval
        hid = DrumHIDInput(engine: engine, clock: clock)
        hid.eventHandler = { [weak self] event in self?.eventHandler?(.hid(event)) }
        engine?.eventHandler = { [weak self] event in self?.eventHandler?(.midi(event)) }
        engine?.stopHandler = { [weak self] in self?.stopRequested = true }
    }

    deinit { pollTimer?.invalidate() }

    public var hasFailed: Bool { engine?.hasFailed ?? false }
    public var isMIDIMode: Bool { engine != nil }
    public var summary: DrumHIDSummary { hid.summary }

    /// Opens the HID manager on the current run loop. On success in MIDI mode,
    /// reports the engine configuration and starts note-off polling. A failed
    /// start still requires `stop()` to release resources.
    public func start() -> IOReturn {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !hasStarted, !isStopped else { return kIOReturnError }
        hasStarted = true
        let status = hid.start()
        guard status == kIOReturnSuccess else { return status }
        if let engine {
            engine.reportConfiguration()
            startPollTimer()
        }
        return status
    }

    /// Single ordered shutdown: stop polling, silence active notes, close HID,
    /// report the summary, then close the MIDI output. Later calls do nothing.
    public func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isStopped else { return }
        isStopped = true
        stopRequested = true
        pollTimer?.invalidate()
        pollTimer = nil
        engine?.silenceAll()
        hid.stop()
        eventHandler?(.captureSummary(hid.summary))
        engine?.close()
    }

    /// Live pad edits; see `MIDIEngine.updatePreset(_:)`. No-op in diagnostic mode.
    public func updatePreset(_ preset: DrumPreset) {
        engine?.updatePreset(preset)
    }

    /// Live routing change; see `MIDIEngine.reconfigure`. In diagnostic mode
    /// `newOutput` is closed and nothing else happens.
    public func reconfigure(output newOutput: (any MIDIOutputPort)?, channel: Int, baseVelocity: Int) throws {
        guard let engine else {
            newOutput?.close()
            return
        }
        try engine.reconfigure(output: newOutput, channel: channel, baseVelocity: baseVelocity)
    }

    /// Sends note-offs that are due according to the session clock.
    public func poll() {
        engine?.poll(at: clock())
    }

    func startPollTimer() {
        guard pollTimer == nil, engine != nil else { return }
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.current.add(timer, forMode: .common)
        pollTimer = timer
    }
}
