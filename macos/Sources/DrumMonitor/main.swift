import CoreFoundation
import CoreMIDI
import Darwin
import DrumCore
import Foundation
import IOKit.hid

private let targetVendorID = 0x1bad
private let targetProductID = 0x0005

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

private struct MIDIConfiguration {
    let preset: DrumPreset
    let output: CoreMIDIOutput
    let channel: Int
    let velocity: Int
}

private final class MIDIController {
    private let preset: DrumPreset
    private let output: CoreMIDIOutput
    private let baseVelocity: Int
    private var scheduler: NoteScheduler
    private var stopHandler: (() -> Void)?
    private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(preset: DrumPreset, output: CoreMIDIOutput, channel: Int, velocity: Int) throws {
        self.preset = preset
        self.output = output
        baseVelocity = velocity
        scheduler = try NoteScheduler(channel: channel)
    }

    func printConfiguration() {
        print("MIDI output=\(quoted(output.outputName)) channel=\(scheduler.channel) fixedVelocity=\(baseVelocity)")
        for pad in DrumPad.allCases {
            let mapping = preset[pad]
            let noteText = mapping.note.map(String.init) ?? "disabled"
            let velocityText = mapping.midiVelocity(baseVelocity: baseVelocity).map(String.init) ?? "silent"
            print("  \(pad.displayName): note=\(noteText) noteLengthNormalized=\(mapping.noteLengthNormalized) noteVolume=\(mapping.noteVolume) velocity=\(velocityText)")
        }
    }

    func hit(_ pad: DrumPad, at timestamp: TimeInterval) {
        let mapping = preset[pad]
        guard let note = mapping.note,
              let velocity = mapping.midiVelocity(baseVelocity: baseVelocity) else {
            print("[\(timestampText())] pad=\(pad.displayName) disabled")
            return
        }

        let duration = DrumCore.noteDurationSeconds(forNormalizedLength: mapping.noteLengthNormalized)
        do {
            let events = try scheduler.trigger(note: note,
                                               velocity: velocity,
                                               duration: duration,
                                               at: timestamp)
            print("[\(timestampText())] pad=\(pad.displayName) note=\(note) velocity=\(velocity) duration=\(String(format: "%.3f", duration))s")
            send(events)
        } catch {
            reportOutputFailure(error)
        }
    }

    func poll(at timestamp: TimeInterval) {
        send(scheduler.advance(to: timestamp))
    }

    func disconnect() {
        send(scheduler.silenceAll())
    }

    func stop() {
        send(scheduler.silenceAll())
    }

    var hasFailed: Bool { failureWasReported }
    private var failureWasReported = false

    func setStopHandler(_ handler: @escaping () -> Void) { stopHandler = handler }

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
        fputs("MIDI output stopped: \(error)\n", stderr)
        stopHandler?()
    }

    private func timestampText() -> String { timestampFormatter.string(from: Date()) }
}

private final class DrumMonitor {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let midi: MIDIController?
    private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private var lastReportByDevice: [UInt: Data] = [:]
    private var lastValueByElement: [String: Int] = [:]
    private var connectedDeviceKeys: Set<UInt> = []
    private var midiDecoder = DrumDecoder()
    private var selectedMIDIDeviceKey: UInt?
    private var rawReportsReceived = 0
    private var rawReportsChanged = 0
    private var elementValueChanges = 0
    private(set) var stopRequested = false
    private var managerOpened = false

    init(midi: MIDIController?) {
        self.midi = midi
        midi?.setStopHandler { [weak self] in self?.stopRequested = true }
    }

    func start() -> IOReturn {
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: NSNumber(value: targetVendorID),
            kIOHIDProductIDKey as String: NSNumber(value: targetProductID)
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()

        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard let context else { return }
            Unmanaged<DrumMonitor>.fromOpaque(context).takeUnretainedValue()
                .deviceMatched(device, result: result)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, result, _, device in
            guard let context else { return }
            Unmanaged<DrumMonitor>.fromOpaque(context).takeUnretainedValue()
                .deviceRemoved(device, result: result)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, result, sender, type, reportID, report, reportLength in
            guard let context else { return }
            Unmanaged<DrumMonitor>.fromOpaque(context).takeUnretainedValue()
                .inputReport(result: result, sender: sender, type: type, reportID: reportID, report: report, length: reportLength)
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context else { return }
            Unmanaged<DrumMonitor>.fromOpaque(context).takeUnretainedValue()
                .inputValue(result: result, value: value)
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        managerOpened = status == kIOReturnSuccess
        if status == kIOReturnSuccess, midi != nil { midi?.printConfiguration() }
        return status
    }

    func deviceMatched(_ device: IOHIDDevice, result: IOReturn) {
        let key = deviceKey(device)
        connectedDeviceKeys.insert(key)
        let product = stringProperty(device, kIOHIDProductKey) ?? "unknown"
        let manufacturer = stringProperty(device, kIOHIDManufacturerKey) ?? "unknown"
        print("[\(timestamp())] connected product=\(quoted(product)) manufacturer=\(quoted(manufacturer)) vendor=0x\(String(targetVendorID, radix: 16)) productID=0x\(String(targetProductID, radix: 16)) status=\(statusText(result))")
        if midi != nil {
            if selectedMIDIDeviceKey == nil {
                selectedMIDIDeviceKey = key
                midiDecoder.reset()
                print("MIDI input selected from first matching controller")
            } else if selectedMIDIDeviceKey != key {
                print("MIDI input ignored: this process uses the first matching controller only")
            }
        } else {
            printElementMetadata(for: device)
        }
    }

    func deviceRemoved(_ device: IOHIDDevice, result: IOReturn) {
        let key = deviceKey(device)
        connectedDeviceKeys.remove(key)
        lastReportByDevice.removeValue(forKey: key)
        lastValueByElement = lastValueByElement.filter { !$0.key.hasPrefix("\(key):") }
        if selectedMIDIDeviceKey == key {
            midiDecoder.reset()
            midi?.disconnect()
            selectedMIDIDeviceKey = nil
        }
        print("[\(timestamp())] disconnected status=\(statusText(result))")
    }

    func inputReport(result: IOReturn,
                     sender: UnsafeMutableRawPointer?,
                     type: IOHIDReportType,
                     reportID: UInt32,
                     report: UnsafeMutablePointer<UInt8>,
                     length: CFIndex) {
        guard result == kIOReturnSuccess, length > 0 else {
            if midi == nil { print("[\(timestamp())] input report error status=\(statusText(result))") }
            return
        }

        rawReportsReceived += 1
        let bytes = Data(bytes: report, count: Int(length))
        let key = sender.map { UInt(bitPattern: $0) } ?? 0
        if let midi {
            guard key == selectedMIDIDeviceKey else { return }
            let hits = midiDecoder.consume(reportID: reportID, bytes: Array(bytes))
            for pad in hits { midi.hit(pad, at: ProcessInfo.processInfo.systemUptime) }
            return
        }

        guard lastReportByDevice[key] != bytes else { return }
        lastReportByDevice[key] = bytes
        rawReportsChanged += 1
        let hexBytes = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        print("[\(timestamp())] report type=\(type) id=0x\(String(reportID, radix: 16)) length=\(length) bytes=\(hexBytes)")
    }

    func inputValue(result: IOReturn, value: IOHIDValue) {
        guard result == kIOReturnSuccess else {
            if midi == nil { print("[\(timestamp())] input value error status=\(statusText(result))") }
            return
        }

        guard midi == nil else { return }
        let element = IOHIDValueGetElement(value)
        let device = IOHIDElementGetDevice(element)
        let key = "\(deviceKey(device)):\(IOHIDElementGetCookie(element))"
        let integerValue = Int(IOHIDValueGetIntegerValue(value))
        guard lastValueByElement[key] != integerValue else { return }

        lastValueByElement[key] = integerValue
        elementValueChanges += 1
        print("[\(timestamp())] value type=\(IOHIDElementGetType(element)) usagePage=0x\(String(IOHIDElementGetUsagePage(element), radix: 16)) usage=0x\(String(IOHIDElementGetUsage(element), radix: 16)) cookie=\(IOHIDElementGetCookie(element)) reportID=\(IOHIDElementGetReportID(element)) value=\(integerValue)")
    }

    func run(until deadline: Date?) {
        let pollInterval: TimeInterval = midi == nil ? 0.25 : 0.005
        while !stopRequested && (deadline.map { Date() < $0 } ?? true) {
            if let midi { midi.poll(at: ProcessInfo.processInfo.systemUptime) }
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: pollInterval))
        }
    }

    func stop() {
        guard !stopRequested || managerOpened else { return }
        stopRequested = true
        midi?.stop()
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        if managerOpened {
            let status = IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            if status != kIOReturnSuccess { print("close status=\(statusText(status))") }
            managerOpened = false
        }
        if midi == nil { printSummary() }
    }

    private func printElementMetadata(for device: IOHIDDevice) {
        guard let rawElements = IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone)),
              let elements = rawElements as? [IOHIDElement] else {
            print("input elements unavailable")
            return
        }

        let inputElements = elements.filter { element in
            let type = IOHIDElementGetType(element)
            return type == kIOHIDElementTypeInput_Misc ||
                type == kIOHIDElementTypeInput_Button ||
                type == kIOHIDElementTypeInput_Axis ||
                type == kIOHIDElementTypeInput_ScanCodes
        }
        print("input elements=\(inputElements.count)")
        for element in inputElements {
            print("  element type=\(IOHIDElementGetType(element)) usagePage=0x\(String(IOHIDElementGetUsagePage(element), radix: 16)) usage=0x\(String(IOHIDElementGetUsage(element), radix: 16)) cookie=\(IOHIDElementGetCookie(element)) reportID=\(IOHIDElementGetReportID(element)) logical=\(IOHIDElementGetLogicalMin(element))...\(IOHIDElementGetLogicalMax(element))")
        }
    }

    private func printSummary() {
        print("capture summary: connected devices=\(connectedDeviceKeys.count), raw reports received=\(rawReportsReceived), changed reports printed=\(rawReportsChanged), changed element values=\(elementValueChanges)")
        if rawReportsReceived == 0 && elementValueChanges == 0 { print("no input received during capture") }
    }

    private func timestamp() -> String { timestampFormatter.string(from: Date()) }

    private func deviceKey(_ device: IOHIDDevice) -> UInt {
        UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
    }

    private func stringProperty(_ device: IOHIDDevice, _ key: String) -> String? {
        IOHIDDeviceGetProperty(device, key as CFString) as? String
    }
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

    let preset: DrumPreset?
    let output: CoreMIDIOutput?
    let midiController: MIDIController?
    if options.midi, let presetPath = options.presetPath {
        let loadedPreset = try DrumPreset.load(from: URL(fileURLWithPath: presetPath))
        let midiOutput = try makeMIDIOutput(named: options.outputName)
        let controller = try MIDIController(preset: loadedPreset,
                                             output: midiOutput,
                                             channel: options.channel,
                                             velocity: options.velocity)
        preset = loadedPreset
        output = midiOutput
        midiController = controller
    } else {
        preset = nil
        output = nil
        midiController = nil
    }
    _ = preset
    let monitor = DrumMonitor(midi: midiController)
    defer {
        monitor.stop()
        output?.close()
    }

    let status = monitor.start()
    guard status == kIOReturnSuccess else { throw CLIError.hidOpen(status) }
    if options.midi {
        print("Listening for Harmonix Wii drum controller (USB 1bad:0005) and sending MIDI. Ctrl-C stops capture.")
    } else {
        print("Listening for Harmonix Wii drum controller (USB 1bad:0005). Ctrl-C stops capture.")
    }

    signal(SIGINT, SIG_IGN)
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    interrupt.setEventHandler { monitor.stop() }
    interrupt.resume()
    defer { interrupt.cancel() }

    let deadline = options.duration.map { Date(timeIntervalSinceNow: $0) }
    monitor.run(until: deadline)
    monitor.stop()
    if midiController?.hasFailed == true { throw CLIError.midiOutputFailed }
}

do {
    try run()
} catch {
    fputs("error: \(error)\n\(usage)", stderr)
    exit(EXIT_FAILURE)
}
