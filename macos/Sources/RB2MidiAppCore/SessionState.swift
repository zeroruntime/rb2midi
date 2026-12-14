import Foundation
import IOKit

/// Human-readable session status shown in the session bar.
public enum SessionState: Equatable, Sendable {
    case stopped
    /// Running; no matching controller is present yet.
    case listening
    case controllerConnected
    /// Running; the controller was unplugged. Listening continues.
    case controllerDisconnected
    /// Stopped: opening HID input was refused (`kIOReturnNotPermitted`).
    case accessDenied
    /// Stopped: HID input could not be opened for another reason.
    case inputError(IOReturn)
    /// Stopped: the MIDI output could not be created or failed while sending.
    case outputError(String)

    public var isRunning: Bool {
        switch self {
        case .listening, .controllerConnected, .controllerDisconnected: true
        default: false
        }
    }

    public var title: String {
        switch self {
        case .stopped: "Stopped"
        case .listening: "Listening"
        case .controllerConnected: "Controller connected"
        case .controllerDisconnected: "Controller disconnected"
        case .accessDenied: "Access denied"
        case .inputError: "Input error"
        case .outputError: "MIDI output error"
        }
    }

    /// Bundle identifier of the packaged app.
    public static let appBundleIdentifier = "org.rb2midi.RB2Midi"

    /// True when running as the packaged .app rather than via `swift run`.
    public static var runsAsBundledApp: Bool { Bundle.main.bundleIdentifier == appBundleIdentifier }

    public var detail: String { detail(bundledApp: Self.runsAsBundledApp) }

    public func detail(bundledApp: Bool) -> String {
        switch self {
        case .stopped: "Press Start to listen for the drum controller."
        case .listening: "Waiting for the Wii drum controller (1bad:0005)."
        case .controllerConnected: "Pads are sent as MIDI."
        case .controllerDisconnected: "Notes were silenced. Reconnect the controller to continue."
        case .accessDenied:
            "macOS refused access to the controller (\(Self.hex(kIOReturnNotPermitted))). Allow Input Monitoring for "
                + (bundledApp
                    ? "RB2Midi"
                    : "the app that launched RB2Midi (for example Terminal)")
                + " in System Settings \u{203A} Privacy & Security, then press Start."
        case .inputError(let status): "Could not open the controller input (\(Self.hex(status)))."
        case .outputError(let message): message
        }
    }

    public var isError: Bool {
        switch self {
        case .accessDenied, .inputError, .outputError: true
        default: false
        }
    }

    static func hex(_ status: IOReturn) -> String {
        "0x" + String(UInt32(bitPattern: status), radix: 16)
    }
}
