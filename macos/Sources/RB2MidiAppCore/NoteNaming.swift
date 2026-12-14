import DrumCore
import Foundation

/// The app's single note-label convention: MIDI 60 = C3, 0 = C-2, 127 = G8.
/// The MIDI number is authoritative; DAWs may label octaves differently.
public enum NoteNaming {
    public static let validRange = 0...127
    public static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    /// Display octaves covering 0...127.
    public static let octaveRange = -2...8

    public static func name(for note: Int) -> String? {
        guard validRange.contains(note) else { return nil }
        return names[note % 12] + String(octave(of: note))
    }

    /// "A#1 (46)", or "Disabled" for `nil`.
    public static func label(for note: Int?) -> String {
        guard let note, let name = name(for: note) else { return "Disabled" }
        return "\(name) (\(note))"
    }

    public static func octave(of note: Int) -> Int { note / 12 - 2 }

    /// The MIDI note for a pitch class (0 = C ... 11 = B) in a display octave,
    /// or `nil` when it falls outside 0...127.
    public static func note(pitchClass: Int, octave: Int) -> Int? {
        guard (0...11).contains(pitchClass) else { return nil }
        let note = (octave + 2) * 12 + pitchClass
        return validRange.contains(note) ? note : nil
    }

    /// Steps a valid note, clamped to 0...127.
    public static func step(_ note: Int, by delta: Int) -> Int {
        min(validRange.upperBound, max(validRange.lowerBound, note + delta))
    }

    /// Parses a numeric MIDI value ("46") or a name in this convention
    /// ("A#1", "Bb1", "c-2"). Returns `nil` for anything out of range.
    public static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let value = Int(trimmed) { return validRange.contains(value) ? value : nil }

        var rest = Substring(trimmed)
        guard let letter = rest.first.map({ String($0).uppercased() }),
              let base = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][letter] else { return nil }
        rest = rest.dropFirst()
        var pitch = base
        if rest.first == "#" { pitch += 1; rest = rest.dropFirst() }
        else if rest.first == "b" { pitch -= 1; rest = rest.dropFirst() }
        guard let octave = Int(rest), octaveRange.contains(octave) else { return nil }
        let note = (octave + 2) * 12 + pitch
        return validRange.contains(note) ? note : nil
    }
}

/// NoteLength1 normalized value <-> displayed note-off duration.
public enum LengthConversion {
    public static var minimumSeconds: Double { seconds(forNormalized: 0) }
    public static var maximumSeconds: Double { seconds(forNormalized: 1) }

    /// The established runtime conversion, rounded to milliseconds.
    public static func seconds(forNormalized length: Double) -> Double {
        DrumCore.noteDurationSeconds(forNormalizedLength: length)
    }

    /// Inverse `x = (ln(seconds) + 3) / 5`, clamped to 0...1. Returns `nil`
    /// for non-finite or nonpositive input.
    public static func normalized(forSeconds seconds: Double) -> Double? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        return min(1, max(0, (log(seconds) + 3) / 5))
    }

    public static func label(forNormalized length: Double) -> String {
        String(format: "%.3f s", locale: Locale(identifier: "en_US_POSIX"), seconds(forNormalized: length))
    }
}

