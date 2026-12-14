import Foundation

public enum MIDIEventKind: Equatable, Sendable {
    case noteOn
    case noteOff
}

public struct ScheduledMIDIEvent: Equatable, Sendable {
    public let kind: MIDIEventKind
    public let channel: UInt8
    public let note: UInt8
    public let velocity: UInt8

    public var statusByte: UInt8 {
        (kind == .noteOn ? 0x90 : 0x80) | (channel - 1)
    }

    public var bytes: [UInt8] { [statusByte, note, velocity] }
}

public enum NoteSchedulerError: Error, CustomStringConvertible {
    case invalidChannel(Int)
    case invalidNote(Int)
    case invalidVelocity(Int)
    case invalidDuration(TimeInterval)
    case invalidTimestamp(TimeInterval)

    public var description: String {
        switch self {
        case .invalidChannel(let value): "MIDI channel must be between 1 and 16 (got \(value))"
        case .invalidNote(let value): "MIDI note must be between 0 and 127 (got \(value))"
        case .invalidVelocity(let value): "MIDI velocity must be between 1 and 127 (got \(value))"
        case .invalidDuration(let value): "note duration must be finite and nonnegative (got \(value))"
        case .invalidTimestamp(let value): "scheduler timestamp must be finite (got \(value))"
        }
    }
}

/// Deterministic note-on/off bookkeeping. Callers provide monotonic timestamps
/// and send the returned events synchronously on their event loop.
public struct NoteScheduler: Sendable {
    private struct ActiveNote: Sendable {
        let deadline: TimeInterval
    }

    public let channel: UInt8
    private var activeNotes: [UInt8: ActiveNote] = [:]

    public init(channel: Int) throws {
        guard (1...16).contains(channel) else { throw NoteSchedulerError.invalidChannel(channel) }
        self.channel = UInt8(channel)
    }

    /// Retriggering the same pitch emits its prior note-off before the new
    /// note-on, then replaces the one active deadline for that pitch.
    public mutating func trigger(note: Int,
                                 velocity: Int,
                                 duration: TimeInterval,
                                 at timestamp: TimeInterval) throws -> [ScheduledMIDIEvent] {
        guard (0...127).contains(note) else { throw NoteSchedulerError.invalidNote(note) }
        guard (1...127).contains(velocity) else { throw NoteSchedulerError.invalidVelocity(velocity) }
        guard duration.isFinite, duration >= 0 else { throw NoteSchedulerError.invalidDuration(duration) }
        guard timestamp.isFinite else { throw NoteSchedulerError.invalidTimestamp(timestamp) }

        var events = advance(to: timestamp)
        let midiNote = UInt8(note)
        if activeNotes.removeValue(forKey: midiNote) != nil {
            events.append(event(.noteOff, note: midiNote, velocity: 0))
        }
        events.append(event(.noteOn, note: midiNote, velocity: UInt8(velocity)))
        activeNotes[midiNote] = ActiveNote(deadline: timestamp + duration)
        return events
    }

    /// Emits all note-offs whose deadline has arrived, in deadline then note order.
    public mutating func advance(to timestamp: TimeInterval) -> [ScheduledMIDIEvent] {
        guard timestamp.isFinite else { return [] }
        let due = activeNotes
            .filter { $0.value.deadline <= timestamp }
            .sorted {
                if $0.value.deadline == $1.value.deadline { return $0.key < $1.key }
                return $0.value.deadline < $1.value.deadline
            }
        for (note, _) in due { activeNotes.removeValue(forKey: note) }
        return due.map { event(.noteOff, note: $0.key, velocity: 0) }
    }

    /// Silences every active pitch, used for disconnect and orderly shutdown.
    public mutating func silenceAll() -> [ScheduledMIDIEvent] {
        let events = activeNotes.keys.sorted().map { event(.noteOff, note: $0, velocity: 0) }
        activeNotes.removeAll()
        return events
    }

    /// Ends one pitch early (live note reassignment). Returns its note-off if
    /// it was active, otherwise nothing. Other deadlines are unaffected.
    public mutating func silence(note: Int) -> [ScheduledMIDIEvent] {
        guard (0...127).contains(note), activeNotes.removeValue(forKey: UInt8(note)) != nil else { return [] }
        return [event(.noteOff, note: UInt8(note), velocity: 0)]
    }

    public var activeNoteNumbers: Set<UInt8> { Set(activeNotes.keys) }

    private func event(_ kind: MIDIEventKind, note: UInt8, velocity: UInt8) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: kind, channel: channel, note: note, velocity: velocity)
    }
}
