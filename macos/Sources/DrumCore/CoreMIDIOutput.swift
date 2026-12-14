import CoreMIDI
import CoreFoundation
import Foundation

public struct MIDIDestination: Hashable, Sendable {
    public let endpoint: MIDIEndpointRef
    public let name: String

    public init(endpoint: MIDIEndpointRef, name: String) {
        self.endpoint = endpoint
        self.name = name
    }
}

public enum CoreMIDIOutputError: Error, CustomStringConvertible {
    case status(String, OSStatus)
    case outputIsClosed

    public var description: String {
        switch self {
        case .status(let operation, let status):
            "\(operation) failed with OSStatus \(status) (0x\(String(UInt32(bitPattern: status), radix: 16)))"
        case .outputIsClosed: "CoreMIDI output is closed"
        }
    }
}

/// Sends three-byte MIDI 1.0 messages either through a virtual source or to an
/// existing MIDI destination. It owns and disposes all CoreMIDI objects.
public final class CoreMIDIOutput: MIDIOutputPort {
    private var client: MIDIClientRef = 0
    private var outputPort: MIDIPortRef = 0
    private var source: MIDIEndpointRef = 0
    private var destination: MIDIEndpointRef = 0
    private var isClosed = false
    public let outputName: String

    private init(outputName: String) { self.outputName = outputName }

    public convenience init(virtualSourceNamed name: String) throws {
        self.init(outputName: name)
        do {
            try createClient()
            var endpoint: MIDIEndpointRef = 0
            try check(MIDISourceCreate(client, name as CFString, &endpoint), "create virtual MIDI source")
            source = endpoint
        } catch {
            close()
            throw error
        }
    }

    public convenience init(destination: MIDIDestination) throws {
        self.init(outputName: destination.name)
        do {
            try createClient()
            var port: MIDIPortRef = 0
            try check(MIDIOutputPortCreate(client, "RB2MIDI Output" as CFString, &port), "create MIDI output port")
            outputPort = port
            self.destination = destination.endpoint
        } catch {
            close()
            throw error
        }
    }

    deinit { close() }

    public var virtualEndpoint: MIDIEndpointRef? { source == 0 ? nil : source }

    public static func destinations() -> [MIDIDestination] {
        (0..<MIDIGetNumberOfDestinations()).compactMap { index in
            let endpoint = MIDIGetDestination(index)
            guard endpoint != 0, let name = endpointName(endpoint) else { return nil }
            return MIDIDestination(endpoint: endpoint, name: name)
        }
    }

    public static func endpointName(_ endpoint: MIDIObjectRef) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyName, &value) == noErr,
              let string = value?.takeRetainedValue() else { return nil }
        return string as String
    }

    public func send(_ event: ScheduledMIDIEvent) throws {
        guard !isClosed else { throw CoreMIDIOutputError.outputIsClosed }
        let capacity = MemoryLayout<MIDIPacketList>.size + 64
        let storage = UnsafeMutableRawPointer.allocate(byteCount: capacity,
                                                       alignment: MemoryLayout<MIDIPacketList>.alignment)
        defer { storage.deallocate() }
        let packetList = storage.bindMemory(to: MIDIPacketList.self, capacity: 1)
        let firstPacket = MIDIPacketListInit(packetList)
        let bytes = event.bytes
        _ = bytes.withUnsafeBufferPointer { buffer in
            MIDIPacketListAdd(packetList,
                              capacity,
                              firstPacket,
                              0,
                              buffer.count,
                              buffer.baseAddress!)
        }

        if source != 0 {
            try check(MIDIReceived(source, packetList), "send MIDI message from virtual source")
        } else if outputPort != 0, destination != 0 {
            try check(MIDISend(outputPort, destination, packetList), "send MIDI message to \(outputName)")
        } else {
            throw CoreMIDIOutputError.outputIsClosed
        }
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        if source != 0 {
            MIDIEndpointDispose(source)
            source = 0
        }
        if outputPort != 0 {
            MIDIPortDispose(outputPort)
            outputPort = 0
        }
        if client != 0 {
            MIDIClientDispose(client)
            client = 0
        }
    }

    private func createClient() throws {
        var newClient: MIDIClientRef = 0
        try check(MIDIClientCreate("RB2MIDI" as CFString, nil, nil, &newClient), "create CoreMIDI client")
        client = newClient
    }

    private func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw CoreMIDIOutputError.status(operation, status) }
    }
}
