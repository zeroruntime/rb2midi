import Foundation

public enum PresetDocumentError: Error, CustomStringConvertible, Equatable {
    case invalidNote(Int)
    case invalidNormalizedValue(String, Double)
    case cannotLocate(String, String, String)
    case verificationFailed(String)

    public var description: String {
        switch self {
        case .invalidNote(let note): "note must be 0...127 or nil (disabled), got \(note)"
        case .invalidNormalizedValue(let field, let value): "\(field) must be a finite value in 0...1, got \(value)"
        case .cannotLocate(let pad, let field, let reason): "cannot safely edit \(field) in <\(pad)>: \(reason)"
        case .verificationFailed(let reason): "refusing to save: \(reason)"
        }
    }
}

/// A preset file that can be edited and saved losslessly. Edits patch only the
/// attribute value of the Note1/NoteLength1/NoteVolume1 elements of the four
/// drum pads inside the original bytes; everything else is preserved.
public struct PresetDocument: Equatable, Sendable {
    public private(set) var preset: DrumPreset
    private var baseline: Data
    private var current: Data

    public init(data: Data) throws {
        preset = try DrumPreset.parse(data: data)
        baseline = data
        current = data
    }

    public static func load(from url: URL) throws -> PresetDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw PresetError.couldNotRead(url.path, error.localizedDescription)
        }
        return try PresetDocument(data: data)
    }

    public static func newFromDefaults() -> PresetDocument {
        // The template is a compile-time constant verified against defaults.xml by tests.
        try! PresetDocument(data: Data(DefaultPresetTemplate.xml.utf8))
    }

    public var hasUnsavedChanges: Bool { current != baseline }

    // MARK: Edits

    /// `nil` disables the note (written as -1).
    public mutating func setNote(_ note: Int?, for pad: DrumPad) throws {
        if let note, !(0...127).contains(note) { throw PresetDocumentError.invalidNote(note) }
        let value = note ?? -1
        guard note != preset[pad].note else { return }
        let patched = try Self.patch(current, pad: pad, element: "Note1", attribute: "intValue", value: String(value))
        update(pad, data: patched) { PadPreset(note: note, noteLengthNormalized: $0.noteLengthNormalized, noteVolume: $0.noteVolume) }
    }

    public mutating func setNoteLength(_ length: Double, for pad: DrumPad) throws {
        let text = try Self.formatted(length, field: "NoteLength1")
        let rounded = Double(text)!
        // Compare as written text so a full-precision value that rounds to the same digits is a no-op.
        guard text != Self.text(preset[pad].noteLengthNormalized) else { return }
        let patched = try Self.patch(current, pad: pad, element: "NoteLength1", attribute: "floatValue", value: text)
        update(pad, data: patched) { PadPreset(note: $0.note, noteLengthNormalized: rounded, noteVolume: $0.noteVolume) }
    }

    public mutating func setNoteVolume(_ volume: Double, for pad: DrumPad) throws {
        let text = try Self.formatted(volume, field: "NoteVolume1")
        let rounded = Double(text)!
        // Compare as written text so a full-precision value that rounds to the same digits is a no-op.
        guard text != Self.text(preset[pad].noteVolume) else { return }
        let patched = try Self.patch(current, pad: pad, element: "NoteVolume1", attribute: "floatValue", value: text)
        update(pad, data: patched) { PadPreset(note: $0.note, noteLengthNormalized: $0.noteLengthNormalized, noteVolume: rounded) }
    }

    // MARK: Saving

    /// Patched bytes, verified to reload as exactly the edited model.
    public func data() throws -> Data {
        let reparsed: DrumPreset
        do {
            reparsed = try DrumPreset.parse(data: current)
        } catch {
            throw PresetDocumentError.verificationFailed("patched file does not parse: \(error)")
        }
        guard reparsed == preset else {
            throw PresetDocumentError.verificationFailed("patched file would load different values than the edited model")
        }
        return current
    }

    /// Atomically writes the verified bytes; on success the baseline is updated.
    public mutating func write(to url: URL) throws {
        let bytes = try data()
        try bytes.write(to: url, options: .atomic)
        baseline = bytes
    }

    // MARK: Internals

    private mutating func update(_ pad: DrumPad, data: Data, _ make: (PadPreset) -> PadPreset) {
        var pads = preset.pads
        pads[pad] = make(preset[pad])
        preset = DrumPreset(pads: pads)
        current = data
    }

    private static func formatted(_ value: Double, field: String) throws -> String {
        guard value.isFinite, (0...1).contains(value) else {
            throw PresetDocumentError.invalidNormalizedValue(field, value)
        }
        return text(value == 0 ? 0 : value) // normalize -0.0
    }

    private static func text(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func find(_ needle: [UInt8], in bytes: [UInt8], from start: Int, to end: Int) -> [Int] {
        guard !needle.isEmpty, end - start >= needle.count else { return [] }
        var hits: [Int] = []
        var i = start
        while i <= end - needle.count {
            if bytes[i] == needle[0], bytes[i..<(i + needle.count)].elementsEqual(needle) { hits.append(i) }
            i += 1
        }
        return hits
    }

    /// Replaces the attribute value of the single `<element ...>` inside the single `<pad>` group.
    private static func patch(_ data: Data, pad: DrumPad, element: String, attribute: String, value: String) throws -> Data {
        func fail(_ reason: String) -> PresetDocumentError { .cannotLocate(pad.rawValue, element, reason) }
        let bytes = [UInt8](data)
        let opens = find(Array("<\(pad.rawValue)>".utf8), in: bytes, from: 0, to: bytes.count)
        let closeTag = Array("</\(pad.rawValue)>".utf8)
        let closes = find(closeTag, in: bytes, from: 0, to: bytes.count)
        guard opens.count == 1, closes.count == 1, opens[0] < closes[0] else { throw fail("group not found exactly once") }
        let groupStart = opens[0] + pad.rawValue.utf8.count + 2
        let groupEnd = closes[0]

        let tags = find(Array("<\(element)".utf8), in: bytes, from: groupStart, to: groupEnd)
            .filter { idx in
                let after = idx + element.utf8.count + 1
                return after < groupEnd && (bytes[after] == 0x20 || bytes[after] == 0x09 || bytes[after] == 0x0A || bytes[after] == 0x0D)
            }
        guard tags.count == 1 else { throw fail("expected exactly one element, found \(tags.count)") }
        let tagStart = tags[0]
        guard let tagEnd = bytes[tagStart..<groupEnd].firstIndex(of: UInt8(ascii: ">")) else { throw fail("unterminated element") }

        let attrs = find(Array("\(attribute)=\"".utf8), in: bytes, from: tagStart, to: tagEnd)
        guard attrs.count == 1 else { throw fail("expected exactly one \(attribute) attribute") }
        let valueStart = attrs[0] + attribute.utf8.count + 2
        guard valueStart < tagEnd, let valueEnd = bytes[valueStart..<tagEnd].firstIndex(of: UInt8(ascii: "\"")) else {
            throw fail("unterminated attribute value")
        }
        var out = Data(bytes[0..<valueStart])
        out.append(contentsOf: Array(value.utf8))
        out.append(contentsOf: bytes[valueEnd...])
        return out
    }
}
