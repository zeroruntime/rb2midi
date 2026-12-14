import CoreFoundation
import Darwin
import DrumCore
import DrumRuntime
import Foundation
import IOKit.hid

private struct Options {
    let duration: TimeInterval?
    let help: Bool
    let midi: Bool
    let presetPath: String?
    let outputName: String?
    let channel: Int
    let velocity: Int
    let listOutputs: Bool

    static func parse(_ arguments: [String]) throws -> Options {
        if arguments.contains("--help") || arguments.contains("-h") {
            return Options(duration: nil, help: true, midi: false, presetPath: nil,
                           outputName: nil, channel: 10, velocity: 100, listOutputs: false)
        }

        var duration: TimeInterval?
        var midi = false
        var presetPath: String?
        var outputName: String?
        var channel = 10
        var velocity = 100
        var listOutputs = false
        var sawChannel = false
        var sawVelocity = false
        var index = 0

        while index < arguments.count {
            switch arguments[index] {
            case "--duration":
                guard index + 1 < arguments.count,
                      let parsed = Double(arguments[index + 1]), parsed.isFinite, parsed > 0 else {
                    throw CLIError.invalidDuration
                }
                duration = parsed
                index += 1
            case "--midi":
                midi = true
            case "--preset":
                guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                    throw CLIError.missingValue("--preset")
                }
                presetPath = arguments[index + 1]
                index += 1
            case "--output":
                guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                    throw CLIError.missingValue("--output")
                }
                outputName = arguments[index + 1]
                index += 1
            case "--channel":
                guard index + 1 < arguments.count, let parsed = Int(arguments[index + 1]), (1...16).contains(parsed) else {
                    throw CLIError.invalidChannel
                }
                channel = parsed
                sawChannel = true
                index += 1
            case "--velocity":
                guard index + 1 < arguments.count, let parsed = Int(arguments[index + 1]), (1...127).contains(parsed) else {
                    throw CLIError.invalidVelocity
                }
                velocity = parsed
                sawVelocity = true
                index += 1
            case "--list-outputs":
                listOutputs = true
            default:
                throw CLIError.unknownOption(arguments[index])
            }
            index += 1
        }

        if listOutputs {
            guard arguments.allSatisfy({ $0 == "--list-outputs" }) else {
                throw CLIError.listOutputsMustStandAlone
            }
            return Options(duration: nil, help: false, midi: false, presetPath: nil,
                           outputName: nil, channel: 10, velocity: 100, listOutputs: true)
        }
        if !midi && (presetPath != nil || outputName != nil || sawChannel || sawVelocity) {
            throw CLIError.midiOptionsRequireMode
        }
        if midi && presetPath == nil { throw CLIError.missingPreset }
        return Options(duration: duration, help: false, midi: midi, presetPath: presetPath,
                       outputName: outputName, channel: channel, velocity: velocity, listOutputs: false)
    }
}

private enum CLIError: Error, CustomStringConvertible {
    case invalidDuration
    case invalidChannel
    case invalidVelocity
    case missingValue(String)
    case missingPreset
    case midiOptionsRequireMode
    case listOutputsMustStandAlone
    case unknownOption(String)
    case outputNotFound(String)
    case outputAmbiguous(String, Int)
    case hidOpen(IOReturn)
    case midiOutputFailed

    var description: String {
        switch self {
        case .invalidDuration: "--duration requires a positive number of seconds"
        case .invalidChannel: "--channel must be between 1 and 16"
        case .invalidVelocity: "--velocity must be between 1 and 127"
        case .missingValue(let option): "\(option) requires a value"
        case .missingPreset: "--midi requires an explicit --preset PATH"
        case .midiOptionsRequireMode: "--preset, --output, --channel, and --velocity require --midi"
        case .listOutputsMustStandAlone: "--list-outputs cannot be combined with other options"
        case .unknownOption(let option): "unknown option: \(option)"
        case .outputNotFound(let name): "no MIDI destination named \(quoted(name)); run with --list-outputs to see available destinations"
        case .outputAmbiguous(let name, let count): "\(count) MIDI destinations are named \(quoted(name)); choose a destination with a unique name"
        case .hidOpen(let status):
            if status == kIOReturnNotPermitted {
                "access denied opening matching HID manager: \(statusText(status)). Launch from macOS Terminal if using a restricted runner"
            } else {
                "could not open matching HID manager: \(statusText(status))"
            }
        case .midiOutputFailed: "MIDI output failed; capture stopped after attempting to silence active notes"
        }
    }
}

private final class CLIEventPrinter {
    private let diagnostic: Bool
    private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(diagnostic: Bool) { self.diagnostic = diagnostic }

    func handle(_ event: DrumSessionEvent) {
        switch event {
        case .hid(let event): handle(event)
        case .midi(let event): handle(event)
        case .captureSummary(let summary):
            guard diagnostic else { return }
            print("capture summary: connected devices=\(summary.connectedDevices), raw reports received=\(summary.rawReportsReceived), changed reports printed=\(summary.rawReportsChanged), changed element values=\(summary.elementValueChanges)")
            if summary.rawReportsReceived == 0 && summary.elementValueChanges == 0 { print("no input received during capture") }
        }
    }

    private func handle(_ event: DrumHIDEvent) {
        switch event {
        case .deviceConnected(let product, let manufacturer, let status):
            print("[\(timestamp())] connected product=\(quoted(product ?? "unknown")) manufacturer=\(quoted(manufacturer ?? "unknown")) vendor=0x\(String(DrumHIDInput.vendorID, radix: 16)) productID=0x\(String(DrumHIDInput.productID, radix: 16)) status=\(statusText(status))")
        case .midiInputSelected:
            print("MIDI input selected from first matching controller")
        case .midiInputIgnored:
            print("MIDI input ignored: this process uses the first matching controller only")
        case .elementMetadata(nil):
            print("input elements unavailable")
        case .elementMetadata(let elements?):
            print("input elements=\(elements.count)")
            for element in elements {
                print("  element type=\(element.type) usagePage=0x\(String(element.usagePage, radix: 16)) usage=0x\(String(element.usage, radix: 16)) cookie=\(element.cookie) reportID=\(element.reportID) logical=\(element.logicalMin)...\(element.logicalMax)")
            }
        case .deviceDisconnected(let status):
            print("[\(timestamp())] disconnected status=\(statusText(status))")
        case .inputReportError(let status):
            print("[\(timestamp())] input report error status=\(statusText(status))")
        case .inputReport(let type, let reportID, let length, let bytes):
            let hexBytes = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
            print("[\(timestamp())] report type=\(type) id=0x\(String(reportID, radix: 16)) length=\(length) bytes=\(hexBytes)")
        case .inputValueError(let status):
            print("[\(timestamp())] input value error status=\(statusText(status))")
        case .elementValueChanged(let element, let value):
            print("[\(timestamp())] value type=\(element.type) usagePage=0x\(String(element.usagePage, radix: 16)) usage=0x\(String(element.usage, radix: 16)) cookie=\(element.cookie) reportID=\(element.reportID) value=\(value)")
        case .closeFailed(let status):
            print("close status=\(statusText(status))")
        case .padsHit:
            break // activity for the GUI; the CLI prints MIDI hit lines instead
        }
    }

    private func handle(_ event: MIDIEngineEvent) {
        switch event {
        case .configuration(let configuration):
            print("MIDI output=\(quoted(configuration.outputName)) channel=\(configuration.channel) fixedVelocity=\(configuration.baseVelocity)")
            for pad in DrumPad.allCases {
                let mapping = configuration.preset[pad]
                let noteText = mapping.note.map(String.init) ?? "disabled"
                let velocityText = mapping.midiVelocity(baseVelocity: configuration.baseVelocity).map(String.init) ?? "silent"
                print("  \(pad.displayName): note=\(noteText) noteLengthNormalized=\(mapping.noteLengthNormalized) noteVolume=\(mapping.noteVolume) velocity=\(velocityText)")
            }
        case .hit(let pad, let note, let velocity, let duration):
            print("[\(timestamp())] pad=\(pad.displayName) note=\(note) velocity=\(velocity) duration=\(String(format: "%.3f", duration))s")
        case .padDisabled(let pad):
            print("[\(timestamp())] pad=\(pad.displayName) disabled")
        case .outputFailed(let error):
            fputs("MIDI output stopped: \(error)\n", stderr)
        }
    }

    private func timestamp() -> String { timestampFormatter.string(from: Date()) }
}

private func quoted(_ value: String) -> String {
    "\"\(value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\""
}

private func statusText(_ status: IOReturn) -> String {
    "\(status) (0x\(String(UInt32(bitPattern: status), radix: 16)))"
}

private let usage = """
Usage: drum-monitor [--duration SECONDS] [--help]
       drum-monitor --midi --preset PATH [--output DESTINATION] [--channel 1..16] [--velocity 1..127] [--duration SECONDS]
       drum-monitor --list-outputs

Capture the Harmonix Wii drum controller (USB 1bad:0005). Without --duration,
capture continues until Ctrl-C. MIDI mode creates a virtual source named
RB2MIDI by default; --output selects one existing destination by exact name.
The explicit preset loads the four pad Note1 and NoteLength1/NoteVolume1 values.
"""

private func listMIDIOutputs() {
    let destinations = CoreMIDIOutput.destinations()
    guard !destinations.isEmpty else {
        print("No MIDI destinations are currently available.")
        return
    }
    for (index, destination) in destinations.enumerated() {
        print("\(index + 1). \(quoted(destination.name))")
    }
}

private func makeMIDIOutput(named name: String?) throws -> CoreMIDIOutput {
    guard let name else { return try CoreMIDIOutput(virtualSourceNamed: "RB2MIDI") }
    let matches = CoreMIDIOutput.destinations().filter { $0.name == name }
    guard !matches.isEmpty else { throw CLIError.outputNotFound(name) }
    guard matches.count == 1, let destination = matches.first else {
        throw CLIError.outputAmbiguous(name, matches.count)
    }
    return try CoreMIDIOutput(destination: destination)
}

private func run() throws {
    _ = setvbuf(stdout, nil, _IOLBF, 0)
    let options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
    if options.help { print(usage); return }
    if options.listOutputs { listMIDIOutputs(); return }

    let engine: MIDIEngine?
    if options.midi, let presetPath = options.presetPath {
        let preset = try DrumPreset.load(from: URL(fileURLWithPath: presetPath))
        let midiOutput = try makeMIDIOutput(named: options.outputName)
        engine = try MIDIEngine(preset: preset,
                                output: midiOutput,
                                channel: options.channel,
                                velocity: options.velocity)
    } else {
        engine = nil
    }
    let printer = CLIEventPrinter(diagnostic: engine == nil)
    let session = DrumSession(engine: engine)
    session.eventHandler = printer.handle
    // stop() silences active notes before it closes the MIDI output.
    defer { session.stop() }

    let status = session.start()
    guard status == kIOReturnSuccess else { throw CLIError.hidOpen(status) }
    if options.midi {
        print("Listening for Harmonix Wii drum controller (USB 1bad:0005) and sending MIDI. Ctrl-C stops capture.")
    } else {
        print("Listening for Harmonix Wii drum controller (USB 1bad:0005). Ctrl-C stops capture.")
    }

    signal(SIGINT, SIG_IGN)
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    interrupt.setEventHandler { session.stop() }
    interrupt.resume()
    defer { interrupt.cancel() }

    let deadline = options.duration.map { Date(timeIntervalSinceNow: $0) }
    let loopInterval: TimeInterval = engine == nil ? 0.25 : DrumSession.defaultPollInterval
    while !session.stopRequested && (deadline.map { Date() < $0 } ?? true) {
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: loopInterval))
    }
    session.stop()
    if session.hasFailed { throw CLIError.midiOutputFailed }
}

do {
    try run()
} catch {
    fputs("error: \(error)\n\(usage)", stderr)
    exit(EXIT_FAILURE)
}
