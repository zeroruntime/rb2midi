import DrumCore
import Foundation

/// Static MIDI settings reported once the HID input opens successfully.
public struct MIDIEngineConfiguration: Equatable, Sendable {
    public let outputName: String
    public let channel: Int
    public let baseVelocity: Int
    public let preset: DrumPreset
}

public enum MIDIEngineEvent {
    case configuration(MIDIEngineConfiguration)
    /// Emitted after the scheduler accepts the hit and before its events are sent.
    case hit(pad: DrumPad, note: Int, velocity: Int, duration: TimeInterval)
    /// The pad has no note or a silent velocity; no MIDI is sent.
    case padDisabled(DrumPad)
    /// Emitted only for the first failure; the stop handler runs right after it.
    case outputFailed(Error)
}

/// Turns pad hits into scheduled MIDI on one output. All methods must be
/// called on the main thread; timestamps must come from a monotonic clock.
public final class MIDIEngine {
    public private(set) var preset: DrumPreset
    public private(set) var baseVelocity: Int
    public var eventHandler: ((MIDIEngineEvent) -> Void)?
    /// Called once, after the first `.outputFailed` event.
    public var stopHandler: (() -> Void)?

    private var output: any MIDIOutputPort
    private var scheduler: NoteScheduler
    private var failureWasReported = false
    private var isClosed = false

    public init(preset: DrumPreset, output: any MIDIOutputPort, channel: Int, velocity: Int) throws {
        self.preset = preset
        self.output = output
        baseVelocity = velocity
        scheduler = try NoteScheduler(channel: channel)
    }

    public var hasFailed: Bool { failureWasReported }
    public var activeNoteNumbers: Set<UInt8> { scheduler.activeNoteNumbers }
    public var outputName: String { output.outputName }

    public var configuration: MIDIEngineConfiguration {
        MIDIEngineConfiguration(outputName: output.outputName,
                                channel: Int(scheduler.channel),
                                baseVelocity: baseVelocity,
                                preset: preset)
    }

    public func reportConfiguration() {
        eventHandler?(.configuration(configuration))
    }

    public func hit(_ pad: DrumPad, at timestamp: TimeInterval) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isClosed else { return }
        let mapping = preset[pad]
        guard let note = mapping.note,
              let velocity = mapping.midiVelocity(baseVelocity: baseVelocity) else {
            eventHandler?(.padDisabled(pad))
            return
        }

        let duration = DrumCore.noteDurationSeconds(forNormalizedLength: mapping.noteLengthNormalized)
        do {
            let events = try scheduler.trigger(note: note,
                                               velocity: velocity,
                                               duration: duration,
                                               at: timestamp)
            eventHandler?(.hit(pad: pad, note: note, velocity: velocity, duration: duration))
            send(events)
        } catch {
            reportOutputFailure(error)
        }
    }

    /// Live pad edit: later hits use `newPreset`. A pad whose note changed or was
    /// disabled has its previous pitch silenced first; volume and length edits
    /// leave sounding notes and their deadlines alone. Pitches are tracked per
    /// MIDI note, so if another pad shares the old pitch, that shared voice is
    /// silenced too. After `close()` the preset is stored but nothing is sent.
    public func updatePreset(_ newPreset: DrumPreset) {
        dispatchPrecondition(condition: .onQueue(.main))
        let oldPreset = preset
        preset = newPreset
        guard !isClosed else { return }
        var events: [ScheduledMIDIEvent] = []
        var silenced = Set<Int>()
        for pad in DrumPad.allCases {
            guard let oldNote = oldPreset[pad].note,
                  oldNote != newPreset[pad].note,
                  silenced.insert(oldNote).inserted else { continue }
            events += scheduler.silence(note: oldNote)
        }
        send(events)
    }

    /// Live routing change. Validates first; on invalid values nothing changes.
    /// Order: silence every sounding note on the current output and channel,
    /// switch to `newOutput` (if given) and `channel`, then close the previous
    /// output. A base-velocity-only change sends nothing and affects later hits.
    /// The caller opens `newOutput` beforehand, so a failure to open it leaves
    /// this engine untouched. If silencing fails, the engine reports the output
    /// failure as usual, keeps its current output (the session will stop), and
    /// closes `newOutput`. After `close()` or a failure, `newOutput` is closed
    /// and nothing else changes.
    public func reconfigure(output newOutput: (any MIDIOutputPort)?, channel: Int, baseVelocity newVelocity: Int) throws {
        dispatchPrecondition(condition: .onQueue(.main))
        guard (1...127).contains(newVelocity) else { throw NoteSchedulerError.invalidVelocity(newVelocity) }
        let newScheduler = try NoteScheduler(channel: channel)
        guard !isClosed, !failureWasReported else {
            newOutput?.close()
            return
        }
        baseVelocity = newVelocity
        let channelChanged = newScheduler.channel != scheduler.channel
        guard newOutput != nil || channelChanged else { return }

        send(scheduler.silenceAll())
        guard !failureWasReported else {
            newOutput?.close()
            return
        }
        scheduler = newScheduler
        if let newOutput {
            let previous = output
            output = newOutput
            previous.close()
        }
    }

    /// Sends note-offs whose deadline is at or before `timestamp`.
    public func poll(at timestamp: TimeInterval) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isClosed else { return }
        send(scheduler.advance(to: timestamp))
    }

    /// Sends note-offs for every tracked pitch (disconnect and shutdown).
    public func silenceAll() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isClosed else { return }
        send(scheduler.silenceAll())
    }

    /// Closes the output. Callers must `silenceAll()` first; `DrumSession.stop()`
    /// does so. Later hits, polls and silences are ignored.
    public func close() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isClosed else { return }
        isClosed = true
        output.close()
    }

    private func send(_ events: [ScheduledMIDIEvent]) {
        do {
            try MIDIEventDelivery.sendBestEffort(events, using: output.send)
        } catch {
            reportOutputFailure(error)
            let remainingOffs = scheduler.silenceAll()
            try? MIDIEventDelivery.sendBestEffort(remainingOffs, using: output.send)
        }
    }

    private func reportOutputFailure(_ error: Error) {
        guard !failureWasReported else { return }
        failureWasReported = true
        eventHandler?(.outputFailed(error))
        stopHandler?()
    }
}
