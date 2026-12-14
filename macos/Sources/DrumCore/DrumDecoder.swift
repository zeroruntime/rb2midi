import Foundation

public enum DrumPad: String, CaseIterable, Hashable, Sendable {
    case red = "RedPad"
    case yellow = "YellowPad"
    case blue = "BluePad"
    case green = "GreenPad"

    public var displayName: String {
        switch self {
        case .red: "red"
        case .yellow: "yellow"
        case .blue: "blue"
        case .green: "green"
        }
    }

    fileprivate var reportFlag: UInt8 {
        switch self {
        case .red: 0x04
        case .yellow: 0x08
        case .blue: 0x01
        case .green: 0x02
        }
    }
}

/// Decodes the observed 27-byte Wii RB1 report format (HID report ID 0).
/// Make one decoder per physical device so held state never crosses devices.
public struct DrumDecoder: Sendable {
    public static let reportLength = 27
    private var heldPads: Set<DrumPad> = []

    public init() {}

    /// Returns only newly pressed pads. Every well-formed report updates held
    /// state: only marker-bearing pad reports can press pads, while idle and
    /// marker-free reports release all pads.
    public mutating func consume(reportID: UInt32, bytes: [UInt8]) -> [DrumPad] {
        guard reportID == 0, bytes.count == Self.reportLength else { return [] }
        let markerAndFlags = bytes[0]
        let flags = markerAndFlags & 0x80 != 0 ? markerAndFlags & 0x0f : 0
        let currentPads = Set(DrumPad.allCases.filter { flags & $0.reportFlag != 0 })
        let newlyPressed = currentPads.subtracting(heldPads)
        heldPads = currentPads
        return DrumPad.allCases.filter { newlyPressed.contains($0) }
    }

    public mutating func reset() {
        heldPads.removeAll()
    }
}
