import CoreFoundation
import DrumCore
import Foundation
import IOKit.hid

/// Snapshot of one HID element's identifying fields, kept in IOKit's own
/// types so callers can format them exactly as IOKit reports them.
public struct DrumHIDElementInfo {
    public let type: IOHIDElementType
    public let usagePage: UInt32
    public let usage: UInt32
    public let cookie: IOHIDElementCookie
    public let reportID: UInt32
    public let logicalMin: CFIndex
    public let logicalMax: CFIndex

    init(_ element: IOHIDElement) {
        type = IOHIDElementGetType(element)
        usagePage = IOHIDElementGetUsagePage(element)
        usage = IOHIDElementGetUsage(element)
        cookie = IOHIDElementGetCookie(element)
        reportID = IOHIDElementGetReportID(element)
        logicalMin = IOHIDElementGetLogicalMin(element)
        logicalMax = IOHIDElementGetLogicalMax(element)
    }
}

public enum DrumHIDEvent {
    case deviceConnected(product: String?, manufacturer: String?, status: IOReturn)
    /// MIDI mode: this device became the MIDI input.
    case midiInputSelected
    /// MIDI mode: another device is already the MIDI input.
    case midiInputIgnored
    /// Diagnostic mode: input elements of a newly matched device, or `nil`
    /// when they could not be read.
    case elementMetadata([DrumHIDElementInfo]?)
    case deviceDisconnected(status: IOReturn)
    /// Diagnostic mode only.
    case inputReportError(status: IOReturn)
    /// Diagnostic mode only: a report whose bytes differ from that device's previous one.
    case inputReport(type: IOHIDReportType, reportID: UInt32, length: Int, bytes: Data)
    /// Diagnostic mode only.
    case inputValueError(status: IOReturn)
    /// Diagnostic mode only: an element value that differs from its previous value.
    case elementValueChanged(DrumHIDElementInfo, value: Int)
    case closeFailed(status: IOReturn)
    /// MIDI mode: pads decoded from the selected controller, emitted before
    /// MIDI handling, so disabled or silent pads still report activity.
    case padsHit([DrumPad])
}

public struct DrumHIDSummary: Equatable, Sendable {
    public let connectedDevices: Int
    public let rawReportsReceived: Int
    public let rawReportsChanged: Int
    public let elementValueChanges: Int
}

/// First-matching-controller policy for MIDI mode, keyed by device identity.
public struct FirstDeviceSelection: Equatable, Sendable {
    public enum MatchOutcome: Equatable, Sendable {
        /// No device was selected; this one now is.
        case selected
        /// A different device is already selected.
        case ignored
        /// This device is already the selected one.
        case alreadySelected
    }

    public private(set) var selectedKey: UInt?

    public init() {}

    public mutating func deviceMatched(_ key: UInt) -> MatchOutcome {
        if selectedKey == nil {
            selectedKey = key
            return .selected
        }
        return selectedKey == key ? .alreadySelected : .ignored
    }

    /// Returns true when the removed device was the selected one.
    public mutating func deviceRemoved(_ key: UInt) -> Bool {
        guard selectedKey == key else { return false }
        selectedKey = nil
        return true
    }

    public func accepts(_ key: UInt) -> Bool { selectedKey == key }
}

/// IOHIDManager wrapper for the Harmonix Wii drum controller. With an engine
/// it decodes the first matching controller into hits; without one it reports
/// raw diagnostic data. Main-thread confined; callbacks arrive on the run loop
/// that called `start()`.
public final class DrumHIDInput {
    public static let vendorID = 0x1bad
    public static let productID = 0x0005

    public var eventHandler: ((DrumHIDEvent) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let engine: MIDIEngine?
    private let clock: () -> TimeInterval
    private var lastReportByDevice: [UInt: Data] = [:]
    private var lastValueByElement: [String: Int] = [:]
    private var connectedDeviceKeys: Set<UInt> = []
    private var midiDecoder = DrumDecoder()
    private var selection = FirstDeviceSelection()
    private var rawReportsReceived = 0
    private var rawReportsChanged = 0
    private var elementValueChanges = 0
    private var scheduledRunLoop: CFRunLoop?
    private var managerOpened = false

    public init(engine: MIDIEngine?, clock: @escaping () -> TimeInterval) {
        self.engine = engine
        self.clock = clock
    }

    deinit {
        if let scheduledRunLoop {
            IOHIDManagerUnscheduleFromRunLoop(manager, scheduledRunLoop, CFRunLoopMode.commonModes.rawValue)
        }
        if managerOpened { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }
    }

    public var summary: DrumHIDSummary {
        DrumHIDSummary(connectedDevices: connectedDeviceKeys.count,
                       rawReportsReceived: rawReportsReceived,
                       rawReportsChanged: rawReportsChanged,
                       elementValueChanges: elementValueChanges)
    }

    /// Schedules the manager on the current run loop and opens it.
    public func start() -> IOReturn {
        dispatchPrecondition(condition: .onQueue(.main))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: NSNumber(value: Self.vendorID),
            kIOHIDProductIDKey as String: NSNumber(value: Self.productID)
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()

        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard let context else { return }
            Unmanaged<DrumHIDInput>.fromOpaque(context).takeUnretainedValue()
                .deviceMatched(device, result: result)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, result, _, device in
            guard let context else { return }
            Unmanaged<DrumHIDInput>.fromOpaque(context).takeUnretainedValue()
                .deviceRemoved(device, result: result)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, result, sender, type, reportID, report, reportLength in
            guard let context else { return }
            Unmanaged<DrumHIDInput>.fromOpaque(context).takeUnretainedValue()
                .inputReport(result: result, sender: sender, type: type, reportID: reportID, report: report, length: reportLength)
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context else { return }
            Unmanaged<DrumHIDInput>.fromOpaque(context).takeUnretainedValue()
                .inputValue(result: result, value: value)
        }, context)

        let runLoop = CFRunLoopGetCurrent()!
        IOHIDManagerScheduleWithRunLoop(manager, runLoop, CFRunLoopMode.commonModes.rawValue)
        scheduledRunLoop = runLoop
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        managerOpened = status == kIOReturnSuccess
        return status
    }

    /// Unschedules and closes the manager. Safe to call more than once.
    public func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        if let scheduledRunLoop {
            IOHIDManagerUnscheduleFromRunLoop(manager, scheduledRunLoop, CFRunLoopMode.commonModes.rawValue)
            self.scheduledRunLoop = nil
        }
        if managerOpened {
            let status = IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            if status != kIOReturnSuccess { eventHandler?(.closeFailed(status: status)) }
            managerOpened = false
        }
    }

    private func deviceMatched(_ device: IOHIDDevice, result: IOReturn) {
        let key = deviceKey(device)
        connectedDeviceKeys.insert(key)
        eventHandler?(.deviceConnected(product: stringProperty(device, kIOHIDProductKey),
                                       manufacturer: stringProperty(device, kIOHIDManufacturerKey),
                                       status: result))
        if engine != nil {
            switch selection.deviceMatched(key) {
            case .selected:
                midiDecoder.reset()
                eventHandler?(.midiInputSelected)
            case .ignored:
                eventHandler?(.midiInputIgnored)
            case .alreadySelected:
                break
            }
        } else {
            eventHandler?(.elementMetadata(inputElements(of: device)))
        }
    }

    private func deviceRemoved(_ device: IOHIDDevice, result: IOReturn) {
        let key = deviceKey(device)
        connectedDeviceKeys.remove(key)
        lastReportByDevice.removeValue(forKey: key)
        lastValueByElement = lastValueByElement.filter { !$0.key.hasPrefix("\(key):") }
        if selection.selectedKey == key {
            midiDecoder.reset()
            engine?.silenceAll()
            _ = selection.deviceRemoved(key)
        }
        eventHandler?(.deviceDisconnected(status: result))
    }

    private func inputReport(result: IOReturn,
                             sender: UnsafeMutableRawPointer?,
                             type: IOHIDReportType,
                             reportID: UInt32,
                             report: UnsafeMutablePointer<UInt8>,
                             length: CFIndex) {
        guard result == kIOReturnSuccess, length > 0 else {
            if engine == nil { eventHandler?(.inputReportError(status: result)) }
            return
        }

        rawReportsReceived += 1
        let bytes = Data(bytes: report, count: Int(length))
        let key = sender.map { UInt(bitPattern: $0) } ?? 0
        if let engine {
            guard selection.accepts(key) else { return }
            let hits = midiDecoder.consume(reportID: reportID, bytes: Array(bytes))
            if !hits.isEmpty { eventHandler?(.padsHit(hits)) }
            for pad in hits { engine.hit(pad, at: clock()) }
            return
        }

        guard lastReportByDevice[key] != bytes else { return }
        lastReportByDevice[key] = bytes
        rawReportsChanged += 1
        eventHandler?(.inputReport(type: type, reportID: reportID, length: length, bytes: bytes))
    }

    private func inputValue(result: IOReturn, value: IOHIDValue) {
        guard result == kIOReturnSuccess else {
            if engine == nil { eventHandler?(.inputValueError(status: result)) }
            return
        }

        guard engine == nil else { return }
        let element = IOHIDValueGetElement(value)
        let device = IOHIDElementGetDevice(element)
        let key = "\(deviceKey(device)):\(IOHIDElementGetCookie(element))"
        let integerValue = Int(IOHIDValueGetIntegerValue(value))
        guard lastValueByElement[key] != integerValue else { return }

        lastValueByElement[key] = integerValue
        elementValueChanges += 1
        eventHandler?(.elementValueChanged(DrumHIDElementInfo(element), value: integerValue))
    }

    private func inputElements(of device: IOHIDDevice) -> [DrumHIDElementInfo]? {
        guard let rawElements = IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone)),
              let elements = rawElements as? [IOHIDElement] else {
            return nil
        }
        return elements
            .filter { element in
                let type = IOHIDElementGetType(element)
                return type == kIOHIDElementTypeInput_Misc ||
                    type == kIOHIDElementTypeInput_Button ||
                    type == kIOHIDElementTypeInput_Axis ||
                    type == kIOHIDElementTypeInput_ScanCodes
            }
            .map(DrumHIDElementInfo.init)
    }

    private func deviceKey(_ device: IOHIDDevice) -> UInt {
        UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
    }

    private func stringProperty(_ device: IOHIDDevice, _ key: String) -> String? {
        IOHIDDeviceGetProperty(device, key as CFString) as? String
    }
}
