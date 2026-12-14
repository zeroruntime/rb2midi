import Foundation

public struct PadPreset: Equatable, Sendable {
    /// `nil` represents the preset's disabled `Note1 intValue="-1"` value.
    public let note: Int?
    /// Raw normalized XML slider value. Use `noteDurationSeconds` to convert it
    /// with the legacy app's note-off timing formula.
    public let noteLengthNormalized: Double
    public let noteVolume: Double

    /// Applies the per-pad volume slider to fixed velocity. Returns `nil` for a
    /// disabled note, zero volume, or invalid base velocity.
    public func midiVelocity(baseVelocity: Int) -> Int? {
        guard note != nil, (1...127).contains(baseVelocity), noteVolume > 0 else { return nil }
        return max(1, min(127, Int((Double(baseVelocity) * noteVolume).rounded())))
    }
}

public struct DrumPreset: Equatable, Sendable {
    public let pads: [DrumPad: PadPreset]

    public subscript(_ pad: DrumPad) -> PadPreset { pads[pad]! }

    public static func load(from url: URL) throws -> DrumPreset {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw PresetError.couldNotRead(url.path, error.localizedDescription)
        }
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> DrumPreset {
        let delegate = PresetXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            if let error = delegate.failure { throw error }
            throw PresetError.malformedXML(parser.parserError?.localizedDescription ?? "invalid XML")
        }
        if let error = delegate.failure { throw error }
        guard delegate.sawSettingsRoot else { throw PresetError.invalidRoot }

        var parsedPads: [DrumPad: PadPreset] = [:]
        for pad in DrumPad.allCases {
            guard let values = delegate.valuesByPad[pad] else {
                throw PresetError.missingPad(pad.rawValue)
            }
            guard let noteValue = values.note else {
                throw PresetError.missingField(pad.rawValue, "Note1")
            }
            guard let length = values.noteLength else {
                throw PresetError.missingField(pad.rawValue, "NoteLength1")
            }
            guard let volume = values.noteVolume else {
                throw PresetError.missingField(pad.rawValue, "NoteVolume1")
            }
            parsedPads[pad] = PadPreset(note: noteValue == -1 ? nil : noteValue,
                                        noteLengthNormalized: length,
                                        noteVolume: volume)
        }
        return DrumPreset(pads: parsedPads)
    }
}

/// Converts the legacy NoteLength1 normalized slider into the app's note-off
/// delay: exp(5*x - 3) seconds, rounded to the nearest millisecond.
public func noteDurationSeconds(forNormalizedLength length: Double) -> TimeInterval {
    (exp(5 * length - 3) * 1_000).rounded() / 1_000
}

public enum PresetError: Error, CustomStringConvertible, Equatable {
    case couldNotRead(String, String)
    case malformedXML(String)
    case invalidRoot
    case missingPad(String)
    case duplicatePad(String)
    case missingField(String, String)
    case duplicateField(String, String)
    case invalidValue(String, String, String)

    public var description: String {
        switch self {
        case .couldNotRead(let path, let reason): "could not read preset \(path): \(reason)"
        case .malformedXML(let reason): "malformed preset XML: \(reason)"
        case .invalidRoot: "preset root element must be <Settings>"
        case .missingPad(let pad): "preset is missing <\(pad)>"
        case .duplicatePad(let pad): "preset contains duplicate <\(pad)> groups"
        case .missingField(let pad, let field): "<\(pad)> is missing \(field)"
        case .duplicateField(let pad, let field): "<\(pad)> contains duplicate \(field)"
        case .invalidValue(let pad, let field, let value): "<\(pad)> has invalid \(field) value \(value)"
        }
    }
}

private struct PadValues {
    var note: Int?
    var noteLength: Double?
    var noteVolume: Double?
}

private final class PresetXMLDelegate: NSObject, XMLParserDelegate {
    var sawSettingsRoot = false
    var failure: PresetError?
    var valuesByPad: [DrumPad: PadValues] = [:]
    private var elementStack: [String] = []

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        defer { elementStack.append(elementName) }

        if elementStack.isEmpty {
            sawSettingsRoot = elementName == "Settings"
            if !sawSettingsRoot { fail(.invalidRoot, parser) }
            return
        }

        guard elementStack.first == "Settings" else { return }
        if elementStack.count == 1, let pad = DrumPad(rawValue: elementName) {
            guard valuesByPad[pad] == nil else {
                fail(.duplicatePad(pad.rawValue), parser)
                return
            }
            valuesByPad[pad] = PadValues()
            return
        }

        guard elementStack.count == 2,
              let pad = DrumPad(rawValue: elementStack[1]),
              var values = valuesByPad[pad] else { return }

        switch elementName {
        case "Note1":
            guard values.note == nil else { fail(.duplicateField(pad.rawValue, elementName), parser); return }
            guard let raw = attributeDict["intValue"], let value = Int(raw), (-1...127).contains(value) else {
                fail(.invalidValue(pad.rawValue, elementName, attributeDict["intValue"] ?? "missing intValue"), parser)
                return
            }
            values.note = value
        case "NoteLength1":
            guard values.noteLength == nil else { fail(.duplicateField(pad.rawValue, elementName), parser); return }
            guard let value = Self.normalizedFloat(attributeDict["floatValue"]), (0...1).contains(value) else {
                fail(.invalidValue(pad.rawValue, elementName, attributeDict["floatValue"] ?? "missing floatValue"), parser)
                return
            }
            values.noteLength = value
        case "NoteVolume1":
            guard values.noteVolume == nil else { fail(.duplicateField(pad.rawValue, elementName), parser); return }
            guard let value = Self.normalizedFloat(attributeDict["floatValue"]), (0...1).contains(value) else {
                fail(.invalidValue(pad.rawValue, elementName, attributeDict["floatValue"] ?? "missing floatValue"), parser)
                return
            }
            values.noteVolume = value
        default:
            break
        }
        valuesByPad[pad] = values
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        if !elementStack.isEmpty { elementStack.removeLast() }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        if failure == nil { failure = .malformedXML(parseError.localizedDescription) }
    }

    private func fail(_ error: PresetError, _ parser: XMLParser) {
        guard failure == nil else { return }
        failure = error
        parser.abortParsing()
    }

    private static func normalizedFloat(_ string: String?) -> Double? {
        guard let string, let value = Double(string), value.isFinite else { return nil }
        return value
    }
}
