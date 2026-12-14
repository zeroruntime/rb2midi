import CoreFoundation
import CoreMIDI
import XCTest
@testable import DrumCore

final class CoreMIDIIntegrationTests: XCTestCase {
    func testVirtualSourceDeliversNoteOnAndNoteOffToCoreMIDIReceiver() throws {
        guard ProcessInfo.processInfo.environment["RUN_COREMIDI_INTEGRATION"] == "1" else {
            throw XCTSkip("set RUN_COREMIDI_INTEGRATION=1 to exercise live CoreMIDI delivery")
        }

        let output = try CoreMIDIOutput(virtualSourceNamed: "RB2MIDI Smoke \(UUID().uuidString)")
        let endpoint = try XCTUnwrap(output.virtualEndpoint)
        var client: MIDIClientRef = 0
        XCTAssertEqual(MIDIClientCreate("RB2MIDI Smoke Receiver" as CFString, nil, nil, &client), noErr)
        defer { MIDIClientDispose(client) }

        let lock = NSLock()
        var messages: [[UInt8]] = []
        var inputPort: MIDIPortRef = 0
        XCTAssertEqual(MIDIInputPortCreateWithBlock(client, "RB2MIDI Smoke Input" as CFString, &inputPort) { packetList, _ in
            let packetOffset = MemoryLayout<MIDIPacketList>.offset(of: \.packet)!
            let firstPacket = UnsafeRawPointer(packetList)
                .advanced(by: packetOffset)
                .assumingMemoryBound(to: MIDIPacket.self)
            var packet = UnsafeMutablePointer(mutating: firstPacket)
            for _ in 0..<Int(packetList.pointee.numPackets) {
                let bytes = withUnsafeBytes(of: packet.pointee.data) {
                    Array($0.prefix(Int(packet.pointee.length)))
                }
                lock.lock()
                messages.append(bytes)
                lock.unlock()
                packet = UnsafeMutablePointer(mutating: MIDIPacketNext(UnsafePointer(packet)))
            }
        }, noErr)
        defer { if inputPort != 0 { MIDIPortDispose(inputPort) } }
        XCTAssertEqual(MIDIPortConnectSource(inputPort, endpoint, nil), noErr)

        // CoreMIDI connects sources asynchronously; probe until the receiver sees traffic.
        var scheduler = try NoteScheduler(channel: 1)
        let probeDeadline = Date().addingTimeInterval(3)
        var connected = false
        while !connected && Date() < probeDeadline {
            for event in try scheduler.trigger(note: 1, velocity: 1, duration: 0.001, at: 0) {
                try output.send(event)
            }
            for event in scheduler.advance(to: 0.002) { try output.send(event) }
            CFRunLoopRunInMode(.defaultMode, 0.05, false)
            lock.lock()
            connected = !messages.isEmpty
            lock.unlock()
        }
        XCTAssertTrue(connected, "CoreMIDI receiver never saw the probe message")
        // Let any in-flight probe packets land, then discard them.
        CFRunLoopRunInMode(.defaultMode, 0.2, false)
        lock.lock()
        messages.removeAll()
        lock.unlock()
        scheduler = try NoteScheduler(channel: 1)
        for event in try scheduler.trigger(note: 60, velocity: 100, duration: 0.01, at: 0) {
            try output.send(event)
        }
        for event in scheduler.advance(to: 0.02) { try output.send(event) }

        // CoreMIDI may coalesce both messages into one packet, so compare the byte stream.
        let deliveryDeadline = Date().addingTimeInterval(5)
        var deliveredBytes: [UInt8] = []
        repeat {
            CFRunLoopRunInMode(.defaultMode, 0.02, false)
            lock.lock()
            deliveredBytes = messages.flatMap { $0 }
            lock.unlock()
        } while deliveredBytes.count < 6 && Date() < deliveryDeadline
        // Allow any unexpected extra bytes to arrive before asserting exact equality.
        CFRunLoopRunInMode(.defaultMode, 0.1, false)
        lock.lock()
        deliveredBytes = messages.flatMap { $0 }
        lock.unlock()
        XCTAssertEqual(deliveredBytes, [0x90, 60, 100, 0x80, 60, 0])
    }
}
