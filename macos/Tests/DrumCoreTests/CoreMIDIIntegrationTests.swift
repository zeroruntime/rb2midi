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

        let receivedTwice = expectation(description: "receiver gets note-on and note-off")
        receivedTwice.expectedFulfillmentCount = 2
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
                receivedTwice.fulfill()
                packet = UnsafeMutablePointer(mutating: MIDIPacketNext(UnsafePointer(packet)))
            }
        }, noErr)
        defer { if inputPort != 0 { MIDIPortDispose(inputPort) } }
        XCTAssertEqual(MIDIPortConnectSource(inputPort, endpoint, nil), noErr)

        var scheduler = try NoteScheduler(channel: 1)
        for event in try scheduler.trigger(note: 60, velocity: 100, duration: 0.01, at: 0) {
            try output.send(event)
        }
        for event in scheduler.advance(to: 0.02) { try output.send(event) }
        wait(for: [receivedTwice], timeout: 5)

        lock.lock()
        let deliveredMessages = messages
        lock.unlock()
        XCTAssertEqual(deliveredMessages, [[0x90, 60, 100], [0x80, 60, 0]])
    }
}
