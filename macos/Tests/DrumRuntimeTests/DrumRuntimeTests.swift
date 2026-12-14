@testable import DrumCore
@testable import DrumRuntime
import Foundation
import XCTest

private struct FakeSendError: Error, CustomStringConvertible {
    let index: Int
    var description: String { "fake send failure #\(index)" }
}

private final class FakeMIDIOutput: MIDIOutputPort {
    enum Entry: Equatable {
        case sent(ScheduledMIDIEvent)
        case failed(ScheduledMIDIEvent)
        case closed
    }

    let outputName = "Fake Output"
    var log: [Entry] = []
    /// Zero-based send attempt indices that throw.
    var failingAttempts: Set<Int> = []
    private var attempts = 0

    func send(_ event: ScheduledMIDIEvent) throws {
        defer { attempts += 1 }
        if failingAttempts.contains(attempts) {
            log.append(.failed(event))
            throw FakeSendError(index: attempts)
        }
        log.append(.sent(event))
    }

    func close() { log.append(.closed) }

    var attempted: [ScheduledMIDIEvent] {
        log.compactMap {
            switch $0 {
            case .sent(let event), .failed(let event): event
            case .closed: nil
            }
        }
    }
}

private enum Recorded: Equatable {
    case configuration(MIDIEngineConfiguration)
    case hit(DrumPad, Int, Int, TimeInterval)
    case padDisabled(DrumPad)
    case outputFailed(String)
    case summary(DrumHIDSummary)
    case hid
}

private func on(_ note: UInt8, _ velocity: UInt8 = 100) -> ScheduledMIDIEvent {
    ScheduledMIDIEvent(kind: .noteOn, channel: 10, note: note, velocity: velocity)
}

private func off(_ note: UInt8) -> ScheduledMIDIEvent {
    ScheduledMIDIEvent(kind: .noteOff, channel: 10, note: note, velocity: 0)
}

/// red=38 and blue=40 last 1.0 s (NoteLength1 0.6), green=42 lasts 1.0 s,
/// yellow is disabled (Note1 -1).
private func testPreset(greenVolume: String = "1") throws -> DrumPreset {
    func pad(_ name: String, _ note: Int, volume: String = "1") -> String {
        "<\(name)><Note1 intValue=\"\(note)\"/><NoteLength1 floatValue=\"0.6\"/><NoteVolume1 floatValue=\"\(volume)\"/></\(name)>"
    }
    let xml = "<Settings>" + pad("RedPad", 38) + pad("YellowPad", -1) + pad("BluePad", 40)
        + pad("GreenPad", 42, volume: greenVolume) + "</Settings>"
    return try DrumPreset.parse(data: Data(xml.utf8))
}

final class MIDIEngineTests: XCTestCase {
    private var output: FakeMIDIOutput!
    private var engine: MIDIEngine!
    private var events: [Recorded] = []
    private var stopCount = 0

    override func setUpWithError() throws {
        try makeEngine(preset: testPreset())
    }

    private func makeEngine(preset: DrumPreset) throws {
        output = FakeMIDIOutput()
        engine = try MIDIEngine(preset: preset, output: output, channel: 10, velocity: 100)
        events = []
        stopCount = 0
        engine.eventHandler = { [unowned self] event in
            switch event {
            case .configuration(let configuration): events.append(.configuration(configuration))
            case .hit(let pad, let note, let velocity, let duration): events.append(.hit(pad, note, velocity, duration))
            case .padDisabled(let pad): events.append(.padDisabled(pad))
            case .outputFailed(let error): events.append(.outputFailed("\(error)"))
            }
        }
        engine.stopHandler = { [unowned self] in stopCount += 1 }
    }

    func testPollAtDeadlineEmitsNoteOff() {
        engine.hit(.red, at: 10)
        XCTAssertEqual(events, [.hit(.red, 38, 100, 1.0)])
        engine.poll(at: 10.999)
        XCTAssertEqual(output.attempted, [on(38)])
        engine.poll(at: 11)
        XCTAssertEqual(output.attempted, [on(38), off(38)])
        XCTAssertTrue(engine.activeNoteNumbers.isEmpty)
    }

    func testSamePitchRetriggerSendsOffBeforeOnAndOldDeadlineDoesNotStopNewNote() {
        engine.hit(.red, at: 0)
        engine.hit(.red, at: 0.5)
        XCTAssertEqual(output.attempted, [on(38), off(38), on(38)])
        engine.poll(at: 1.0)
        XCTAssertEqual(output.attempted, [on(38), off(38), on(38)], "old deadline must not stop the newer hit")
        XCTAssertEqual(engine.activeNoteNumbers, [38])
        engine.poll(at: 1.5)
        XCTAssertEqual(output.attempted, [on(38), off(38), on(38), off(38)])
    }

    func testDisabledAndSilentPadsSendNoMIDIAndReportDisabled() throws {
        try makeEngine(preset: testPreset(greenVolume: "0"))
        engine.hit(.yellow, at: 0)
        engine.hit(.green, at: 0)
        XCTAssertEqual(output.log, [])
        XCTAssertEqual(events, [.padDisabled(.yellow), .padDisabled(.green)])
        XCTAssertFalse(engine.hasFailed)
    }

    func testSendFailureAttemptsRemainingOffsSkipsOnsSilencesTrackedNotesAndStopsOnce() {
        engine.hit(.red, at: 0)
        engine.hit(.blue, at: 0)
        XCTAssertEqual(output.attempted, [on(38), on(40)])

        // At t=1 the batch is [off38, off40, on42]; the first off fails.
        output.failingAttempts = [2]
        engine.hit(.green, at: 1)
        XCTAssertEqual(output.log, [
            .sent(on(38)), .sent(on(40)),
            .failed(off(38)),
            .sent(off(40)),
            // on42 skipped; cleanup silences the pitch the scheduler still tracks.
            .sent(off(42))
        ])
        XCTAssertTrue(engine.hasFailed)
        XCTAssertEqual(stopCount, 1)
        XCTAssertTrue(engine.activeNoteNumbers.isEmpty)
        XCTAssertEqual(events, [.hit(.red, 38, 100, 1.0), .hit(.blue, 40, 100, 1.0),
                                .hit(.green, 42, 100, 1.0), .outputFailed("fake send failure #2")])

        // A later failure is not reported again.
        output.failingAttempts = [5]
        engine.hit(.red, at: 2)
        XCTAssertEqual(output.log.last, .sent(off(38)))
        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(events.filter { if case .outputFailed = $0 { true } else { false } }.count, 1)
    }

    func testConfigurationReportsOutputChannelAndVelocity() throws {
        engine.reportConfiguration()
        XCTAssertEqual(events, [.configuration(MIDIEngineConfiguration(outputName: "Fake Output",
                                                                        channel: 10,
                                                                        baseVelocity: 100,
                                                                        preset: try testPreset()))])
    }

    func testCloseIsIdempotentAndIgnoresLaterActivity() {
        engine.close()
        engine.close()
        engine.hit(.red, at: 0)
        engine.poll(at: 5)
        engine.silenceAll()
        XCTAssertEqual(output.log, [.closed])
        XCTAssertTrue(events.isEmpty)
    }

    // MARK: Live pad edits

    private func livePreset(red: Int = 38, blue: Int = 40, redLength: String = "0.6",
                            redVolume: String = "1") throws -> DrumPreset {
        func pad(_ name: String, _ note: Int, length: String = "0.6", volume: String = "1") -> String {
            "<\(name)><Note1 intValue=\"\(note)\"/><NoteLength1 floatValue=\"\(length)\"/><NoteVolume1 floatValue=\"\(volume)\"/></\(name)>"
        }
        let xml = "<Settings>" + pad("RedPad", red, length: redLength, volume: redVolume) + pad("YellowPad", -1)
            + pad("BluePad", blue) + pad("GreenPad", 42) + "</Settings>"
        return try DrumPreset.parse(data: Data(xml.utf8))
    }

    func testLiveVolumeAndLengthEditsAffectOnlyLaterHitsAndKeepOldDeadline() throws {
        engine.hit(.red, at: 0) // 38 for 1.0 s
        engine.updatePreset(try livePreset(redLength: "0.28", redVolume: "0.5"))
        XCTAssertEqual(output.attempted, [on(38)], "volume/length edits must not send anything")
        engine.poll(at: 0.5)
        XCTAssertEqual(output.attempted, [on(38)], "old 1.0 s deadline is kept")
        engine.poll(at: 1.0)
        XCTAssertEqual(output.attempted, [on(38), off(38)])
        engine.hit(.red, at: 2)
        engine.poll(at: 2.201)
        XCTAssertEqual(output.attempted, [on(38), off(38), on(38, 50)])
        engine.poll(at: 2.202) // 0.28 -> 0.202 s
        XCTAssertEqual(output.attempted, [on(38), off(38), on(38, 50), off(38)])
        XCTAssertEqual(engine.activeNoteNumbers, [])
    }

    func testLiveNoteChangeSilencesOnlyThatPadsOldPitch() throws {
        engine.hit(.red, at: 0)
        engine.hit(.blue, at: 0)
        engine.updatePreset(try livePreset(red: 50))
        XCTAssertEqual(output.attempted, [on(38), on(40), off(38)])
        XCTAssertEqual(engine.activeNoteNumbers, [40])
        engine.hit(.red, at: 0.1)
        XCTAssertEqual(output.attempted.last, on(50))
        engine.poll(at: 1.1)
        XCTAssertEqual(engine.activeNoteNumbers, [], "no stuck notes")
    }

    func testLiveDisableSilencesActivePitchAndLaterHitsAreDisabled() throws {
        engine.hit(.red, at: 0)
        var pads = try livePreset().pads
        pads[.red] = PadPreset(note: nil, noteLengthNormalized: 0.6, noteVolume: 1)
        engine.updatePreset(DrumPreset(pads: pads))
        XCTAssertEqual(output.attempted, [on(38), off(38)])
        engine.hit(.red, at: 0.5)
        XCTAssertEqual(output.attempted, [on(38), off(38)])
        XCTAssertEqual(events.last, .padDisabled(.red))
    }

    /// Pitches are tracked per MIDI note: reassigning one pad silences a voice
    /// that another pad sharing the old pitch started.
    func testLiveNoteChangeSilencesSharedPitchVoice() throws {
        try makeEngine(preset: try livePreset(red: 38, blue: 38))
        engine.hit(.blue, at: 0)
        engine.updatePreset(try livePreset(red: 50, blue: 38))
        XCTAssertEqual(output.attempted, [on(38), off(38)])
        XCTAssertEqual(engine.activeNoteNumbers, [])
    }

    func testLiveEditSendFailureStopsOnce() throws {
        engine.hit(.red, at: 0)
        output.failingAttempts = [1]
        engine.updatePreset(try livePreset(red: 50))
        XCTAssertTrue(engine.hasFailed)
        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(engine.preset[.red].note, 50)
    }

    func testLiveEditAfterCloseStoresPresetWithoutSending() throws {
        engine.hit(.red, at: 0)
        engine.silenceAll()
        engine.close()
        engine.updatePreset(try livePreset(red: 50))
        XCTAssertEqual(output.log, [.sent(on(38)), .sent(off(38)), .closed])
        XCTAssertEqual(engine.preset[.red].note, 50)
    }

    // MARK: Live routing changes

    private func ev(_ kind: MIDIEventKind, _ note: UInt8, channel: UInt8, _ velocity: UInt8 = 100) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: kind, channel: channel, note: note, velocity: kind == .noteOn ? velocity : 0)
    }

    func testBaseVelocityChangeSendsNothingAndAffectsLaterHits() throws {
        engine.hit(.red, at: 0)
        try engine.reconfigure(output: nil, channel: 10, baseVelocity: 64)
        XCTAssertEqual(output.attempted, [on(38)])
        engine.hit(.blue, at: 0.1)
        XCTAssertEqual(output.attempted, [on(38), on(40, 64)])
        XCTAssertEqual(engine.configuration.baseVelocity, 64)
        engine.poll(at: 1.1)
        XCTAssertEqual(engine.activeNoteNumbers, [])
    }

    func testChannelChangeSilencesOnOldChannelThenUsesNewChannel() throws {
        engine.hit(.red, at: 0)
        engine.hit(.blue, at: 0)
        try engine.reconfigure(output: nil, channel: 2, baseVelocity: 100)
        XCTAssertEqual(output.attempted, [on(38), on(40), off(38), off(40)])
        engine.hit(.red, at: 0.5)
        engine.poll(at: 1.5)
        XCTAssertEqual(Array(output.attempted.suffix(2)),
                       [ev(.noteOn, 38, channel: 2), ev(.noteOff, 38, channel: 2)])
        XCTAssertEqual(engine.configuration.channel, 2)
        XCTAssertFalse(output.log.contains(.closed))
    }

    func testOutputSwitchSilencesOldThenClosesItAndSendsToNew() throws {
        let newOutput = FakeMIDIOutput()
        engine.hit(.red, at: 0)
        try engine.reconfigure(output: newOutput, channel: 10, baseVelocity: 100)
        XCTAssertEqual(output.log, [.sent(on(38)), .sent(off(38)), .closed])
        engine.hit(.blue, at: 0.1)
        engine.poll(at: 1.1)
        XCTAssertEqual(newOutput.log, [.sent(on(40)), .sent(off(40))])
        engine.silenceAll()
        engine.close()
        XCTAssertEqual(newOutput.log.last, .closed)
        XCTAssertEqual(output.log.filter { $0 == .closed }.count, 1)
    }

    func testInvalidReconfigureThrowsAndChangesNothing() {
        let newOutput = FakeMIDIOutput()
        engine.hit(.red, at: 0)
        XCTAssertThrowsError(try engine.reconfigure(output: newOutput, channel: 17, baseVelocity: 100))
        XCTAssertThrowsError(try engine.reconfigure(output: newOutput, channel: 1, baseVelocity: 0))
        XCTAssertEqual(output.log, [.sent(on(38))])
        XCTAssertTrue(newOutput.log.isEmpty, "caller keeps ownership on a validation error")
        XCTAssertEqual(engine.configuration.channel, 10)
        XCTAssertEqual(engine.configuration.baseVelocity, 100)
    }

    func testSilenceFailureDuringSwitchKeepsOldOutputAndClosesNewOne() throws {
        let newOutput = FakeMIDIOutput()
        engine.hit(.red, at: 0)
        output.failingAttempts = [1]
        try engine.reconfigure(output: newOutput, channel: 10, baseVelocity: 100)
        XCTAssertTrue(engine.hasFailed)
        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(newOutput.log, [.closed])
        XCTAssertFalse(output.log.contains(.closed), "the session's ordered stop closes it")
        XCTAssertEqual(engine.outputName, output.outputName)
    }

    func testReconfigureAfterCloseOnlyClosesNewOutput() throws {
        let newOutput = FakeMIDIOutput()
        engine.close()
        try engine.reconfigure(output: newOutput, channel: 3, baseVelocity: 50)
        XCTAssertEqual(newOutput.log, [.closed])
        XCTAssertEqual(output.log, [.closed])
    }
}

final class DrumSessionTests: XCTestCase {
    private var output: FakeMIDIOutput!
    private var engine: MIDIEngine!
    private var now: TimeInterval = 0
    private var session: DrumSession!
    private var events: [Recorded] = []

    override func setUpWithError() throws {
        output = FakeMIDIOutput()
        engine = try MIDIEngine(preset: testPreset(), output: output, channel: 10, velocity: 100)
        now = 0
        events = []
        session = DrumSession(engine: engine, clock: { [unowned self] in now })
        session.eventHandler = { [unowned self] event in
            switch event {
            case .captureSummary(let summary): events.append(.summary(summary))
            case .midi(.outputFailed(let error)): events.append(.outputFailed("\(error)"))
            case .midi: break
            case .hid: events.append(.hid)
            }
        }
    }

    override func tearDown() {
        session?.stop()
        session = nil
    }

    func testStopSilencesPendingNotesBeforeClosingOutputAndIsIdempotent() {
        engine.hit(.red, at: 0)
        engine.hit(.blue, at: 0)
        session.stop()
        XCTAssertEqual(output.log, [.sent(on(38)), .sent(on(40)), .sent(off(38)), .sent(off(40)), .closed])
        XCTAssertTrue(session.isStopped)
        XCTAssertTrue(session.stopRequested)
        XCTAssertEqual(events, [.summary(DrumHIDSummary(connectedDevices: 0, rawReportsReceived: 0,
                                                        rawReportsChanged: 0, elementValueChanges: 0))])

        session.stop()
        XCTAssertEqual(output.log.filter { $0 == .closed }.count, 1)
        XCTAssertEqual(output.log.count, 5)
        XCTAssertEqual(events.count, 1)
        XCTAssertFalse(session.hasFailed)
    }

    func testFailureDuringStopFlushStillClosesAndReportsFailure() {
        engine.hit(.red, at: 0)
        output.failingAttempts = [1]
        session.stop()
        XCTAssertEqual(output.log, [.sent(on(38)), .failed(off(38)), .closed])
        XCTAssertTrue(session.hasFailed)
        XCTAssertEqual(events.first, .outputFailed("fake send failure #1"))
    }

    func testOutputFailureRequestsStopWithoutStopping() {
        engine.hit(.red, at: 0)
        output.failingAttempts = [1]
        engine.hit(.blue, at: 0)
        XCTAssertTrue(session.stopRequested)
        XCTAssertFalse(session.isStopped)
        XCTAssertFalse(output.log.contains(.closed))
        session.stop()
        XCTAssertEqual(output.log.last, .closed)
    }

    func testPollUsesInjectedClock() {
        engine.hit(.red, at: 0)
        now = 0.5
        session.poll()
        XCTAssertEqual(output.attempted, [on(38)])
        now = 1.0
        session.poll()
        XCTAssertEqual(output.attempted, [on(38), off(38)])
    }

    func testPollTimerSendsDueNoteOffsOnRunLoopAndStopInvalidatesIt() {
        engine.hit(.red, at: 0)
        now = 1.0
        session.startPollTimer()
        let timer = session.pollTimer
        XCTAssertNotNil(timer)
        let deadline = Date(timeIntervalSinceNow: 2)
        while output.attempted.count < 2 && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        XCTAssertEqual(output.attempted, [on(38), off(38)])
        session.stop()
        XCTAssertNil(session.pollTimer)
        XCTAssertEqual(timer?.isValid, false)
    }

    func testDiagnosticSessionStopReportsSummaryOnce() {
        let diagnostic = DrumSession(engine: nil)
        var summaries = 0
        diagnostic.eventHandler = { if case .captureSummary = $0 { summaries += 1 } }
        diagnostic.startPollTimer()
        XCTAssertNil(diagnostic.pollTimer, "diagnostic mode needs no poll timer")
        diagnostic.stop()
        diagnostic.stop()
        XCTAssertEqual(summaries, 1)
        XCTAssertFalse(diagnostic.hasFailed)
    }
}

final class FirstDeviceSelectionTests: XCTestCase {
    func testFirstMatchedDeviceIsSelectedAndOthersIgnored() {
        var selection = FirstDeviceSelection()
        XCTAssertFalse(selection.accepts(1))
        XCTAssertEqual(selection.deviceMatched(1), .selected)
        XCTAssertEqual(selection.deviceMatched(2), .ignored)
        XCTAssertEqual(selection.deviceMatched(1), .alreadySelected)
        XCTAssertTrue(selection.accepts(1))
        XCTAssertFalse(selection.accepts(2))
    }

    func testRemovingSelectedDeviceAllowsNextMatchToBeSelected() {
        var selection = FirstDeviceSelection()
        _ = selection.deviceMatched(1)
        _ = selection.deviceMatched(2)
        XCTAssertFalse(selection.deviceRemoved(2))
        XCTAssertEqual(selection.selectedKey, 1)
        XCTAssertTrue(selection.deviceRemoved(1))
        XCTAssertNil(selection.selectedKey)
        XCTAssertFalse(selection.accepts(1))
        XCTAssertEqual(selection.deviceMatched(2), .selected)
    }
}
