import XCTest
@testable import DrumCore

final class DrumDecoderTests: XCTestCase {
    func testDecodesAllFourPadsAndSimultaneousHits() {
        var decoder = DrumDecoder()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])

        decoder.reset()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x08)), [.yellow])
        decoder.reset()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x01)), [.blue])
        decoder.reset()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x02)), [.green])

        decoder.reset()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x06)), [.red, .green])
    }

    func testHeldReportsDoNotDuplicateAndReleaseAllowsRetrigger() {
        var decoder = DrumDecoder()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x00, marker: false)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])
    }

    func testMarkerFreeAndIdleReportsReleaseButNeverTriggerPads() {
        var decoder = DrumDecoder()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x14, marker: false)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x00, marker: false)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x00, marker: false)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x14, marker: false)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])
    }

    func testReplayHitIdleHitProducesTwoPadHits() {
        var decoder = DrumDecoder()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x84)), [.red])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x00, marker: false)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x84)), [.red])
    }

    func testMalformedAndNonzeroReportIDAreIgnored() {
        var decoder = DrumDecoder()
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04).dropLast()), [])
        XCTAssertEqual(decoder.consume(reportID: 1, bytes: report(0x04)), [])
        XCTAssertEqual(decoder.consume(reportID: 0, bytes: report(0x04)), [.red])
    }

    private func report(_ flags: UInt8, marker: Bool = true) -> [UInt8] {
        [marker ? (0x80 | flags) : flags] + Array(repeating: 0, count: DrumDecoder.reportLength - 1)
    }
}

final class DrumPresetTests: XCTestCase {
    func testLegacyNoteLengthConversionMatchesKnownValuesAndEndpoints() {
        XCTAssertEqual(noteDurationSeconds(forNormalizedLength: 0.5), 0.607, accuracy: 0.00001)
        XCTAssertEqual(noteDurationSeconds(forNormalizedLength: 0.28), 0.202, accuracy: 0.00001)
        XCTAssertEqual(noteDurationSeconds(forNormalizedLength: 0.606667), 1.034, accuracy: 0.00001)
        XCTAssertEqual(noteDurationSeconds(forNormalizedLength: 0), 0.050, accuracy: 0.00001)
        XCTAssertEqual(noteDurationSeconds(forNormalizedLength: 1), 7.389, accuracy: 0.00001)
    }

    func testParsesFourPadMappingsAndKeepsDisabledAndSecondaryNotesDistinct() throws {
        let preset = try DrumPreset.parse(data: Data(presetXML().utf8))
        XCTAssertEqual(preset[.red].note, 75)
        XCTAssertEqual(preset[.yellow].note, nil)
        XCTAssertEqual(preset[.blue].note, 2)
        XCTAssertEqual(preset[.green].note, 56)
        XCTAssertEqual(preset[.yellow].noteLengthNormalized, 0.506667, accuracy: 0.000001)
        XCTAssertEqual(preset[.red].noteVolume, 0.993333, accuracy: 0.000001)
        XCTAssertEqual(preset[.red].midiVelocity(baseVelocity: 100), 99)
        XCTAssertNil(preset[.yellow].midiVelocity(baseVelocity: 100))
        XCTAssertNil(preset[.blue].midiVelocity(baseVelocity: 0))
    }

    func testIgnoresUnrelatedGroupsAndFields() throws {
        let xml = presetXML().replacingOccurrences(of: "</Settings>", with: "<Kick><Note1 intValue=\"19\"/></Kick></Settings>")
        let preset = try DrumPreset.parse(data: Data(xml.utf8))
        XCTAssertEqual(preset[.green].note, 56)
    }

    func testEveryExistingRepositoryPresetLoads() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        // Only defaults.xml is tracked; personal presets are checked when present locally.
        let personal = ["myset.xml", "myset2.xml", "myset3.xml", "myset4.xml",
                        "myset4b worship with claves.xml", "myset4b worship.xml", "myset4b.xml",
                        "mysetpraises5.xml", "praisesclap.xml"]
            .map { repoRoot.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let defaults = repoRoot.appendingPathComponent("defaults.xml")
        XCTAssertTrue(FileManager.default.fileExists(atPath: defaults.path), "missing defaults.xml")
        let presetFiles = [defaults] + personal
        for file in presetFiles {
            XCTAssertNoThrow(try DrumPreset.load(from: file), "could not load \(file.lastPathComponent)")
        }
    }

    func testRejectsMissingPadAndRequiredFields() {
        let missingPad = presetXML().replacingOccurrences(of: "<GreenPad><Note1 intValue=\"56\"/><NoteLength1 floatValue=\"0.5\"/><NoteVolume1 floatValue=\"1\"/></GreenPad>", with: "")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(missingPad.utf8))) { error in
            XCTAssertEqual(error as? PresetError, .missingPad("GreenPad"))
        }

        let missingLength = presetXML().replacingOccurrences(of: "<NoteLength1 floatValue=\"0.5\"/>", with: "")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(missingLength.utf8))) { error in
            XCTAssertEqual(error as? PresetError, .missingField("RedPad", "NoteLength1"))
        }
    }

    func testRejectsDuplicateGroupsAndFields() {
        let duplicatePad = presetXML().replacingOccurrences(of: "</Settings>", with: "<RedPad><Note1 intValue=\"1\"/></RedPad></Settings>")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(duplicatePad.utf8))) { error in
            XCTAssertEqual(error as? PresetError, .duplicatePad("RedPad"))
        }

        let duplicateField = presetXML().replacingOccurrences(of: "<Note1 intValue=\"75\"/>", with: "<Note1 intValue=\"75\"/><Note1 intValue=\"76\"/>")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(duplicateField.utf8))) { error in
            XCTAssertEqual(error as? PresetError, .duplicateField("RedPad", "Note1"))
        }
    }

    func testRejectsOutOfRangeOrMalformedRequiredValues() {
        let badNote = presetXML().replacingOccurrences(of: "<Note1 intValue=\"75\"/>", with: "<Note1 intValue=\"128\"/>")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(badNote.utf8)))

        let badLength = presetXML().replacingOccurrences(of: "<NoteLength1 floatValue=\"0.5\"/>", with: "<NoteLength1 floatValue=\"1.1\"/>")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(badLength.utf8)))

        let badVolume = presetXML().replacingOccurrences(of: "<NoteVolume1 floatValue=\"1\"/>", with: "<NoteVolume1 floatValue=\"nan\"/>")
        XCTAssertThrowsError(try DrumPreset.parse(data: Data(badVolume.utf8)))
        XCTAssertThrowsError(try DrumPreset.parse(data: Data("<Broken>".utf8)))
    }

    private func presetXML() -> String {
        """
        <Settings>
          <RedPad><Note1 intValue="75"/><NoteLength1 floatValue="0.5"/><NoteVolume1 floatValue="0.993333"/><PedalMod enumValue="Kick"/></RedPad>
          <YellowPad><Note1 intValue="-1"/><NoteLength1 floatValue="0.506667"/><NoteVolume1 floatValue="1"/></YellowPad>
          <BluePad><Note1 intValue="2"/><NoteLength1 floatValue="0.533333"/><NoteVolume1 floatValue="1"/></BluePad>
          <GreenPad><Note1 intValue="56"/><NoteLength1 floatValue="0.5"/><NoteVolume1 floatValue="1"/></GreenPad>
          <YellowCymbal><Note1 intValue="46"/></YellowCymbal>
        </Settings>
        """
    }
}

final class NoteSchedulerTests: XCTestCase {
    func testSilenceNoteEndsOnlyThatActivePitch() throws {
        var scheduler = try NoteScheduler(channel: 10)
        _ = try scheduler.trigger(note: 38, velocity: 100, duration: 1, at: 0)
        _ = try scheduler.trigger(note: 40, velocity: 100, duration: 1, at: 0)
        XCTAssertEqual(scheduler.silence(note: 38),
                       [ScheduledMIDIEvent(kind: .noteOff, channel: 10, note: 38, velocity: 0)])
        XCTAssertEqual(scheduler.silence(note: 38), [])
        XCTAssertEqual(scheduler.silence(note: 200), [])
        XCTAssertEqual(scheduler.activeNoteNumbers, [40])
        XCTAssertEqual(scheduler.advance(to: 1).map(\.note), [40])
    }

    func testSupportsSimultaneousNotesAndDifferentLengths() throws {
        var scheduler = try NoteScheduler(channel: 10)
        XCTAssertEqual(try scheduler.trigger(note: 60, velocity: 100, duration: 0.2, at: 1), [on(60, 100)])
        XCTAssertEqual(try scheduler.trigger(note: 61, velocity: 80, duration: 0.5, at: 1.1), [on(61, 80)])
        XCTAssertEqual(scheduler.advance(to: 1.19), [])
        XCTAssertEqual(scheduler.advance(to: 1.2), [off(60)])
        XCTAssertEqual(scheduler.advance(to: 1.59), [])
        XCTAssertEqual(scheduler.advance(to: 1.6), [off(61)])
    }

    func testRetriggerOffPrecedesOnAndOldDeadlineCannotSilenceNewHit() throws {
        var scheduler = try NoteScheduler(channel: 10)
        XCTAssertEqual(try scheduler.trigger(note: 42, velocity: 90, duration: 10, at: 0), [on(42, 90)])
        XCTAssertEqual(try scheduler.trigger(note: 42, velocity: 100, duration: 8, at: 5), [off(42), on(42, 100)])
        XCTAssertEqual(scheduler.advance(to: 10), [])
        XCTAssertEqual(scheduler.advance(to: 13), [off(42)])
    }

    func testExpiredSamePitchIsTurnedOffBeforeNewOn() throws {
        var scheduler = try NoteScheduler(channel: 10)
        XCTAssertEqual(try scheduler.trigger(note: 35, velocity: 100, duration: 1, at: 0), [on(35, 100)])
        XCTAssertEqual(try scheduler.trigger(note: 35, velocity: 90, duration: 2, at: 1), [off(35), on(35, 90)])
    }

    func testShutdownSilencesEveryActiveNoteAndClearsState() throws {
        var scheduler = try NoteScheduler(channel: 10)
        _ = try scheduler.trigger(note: 50, velocity: 100, duration: 10, at: 0)
        _ = try scheduler.trigger(note: 48, velocity: 100, duration: 10, at: 0)
        XCTAssertEqual(scheduler.silenceAll(), [off(48), off(50)])
        XCTAssertEqual(scheduler.activeNoteNumbers, [])
        XCTAssertEqual(scheduler.silenceAll(), [])
    }

    func testEventUsesRequestedMIDIChannel() throws {
        var scheduler = try NoteScheduler(channel: 10)
        let event = try XCTUnwrap(scheduler.trigger(note: 60, velocity: 100, duration: 1, at: 0).first)
        XCTAssertEqual(event.bytes, [0x99, 60, 100])
        XCTAssertEqual(off(60).bytes, [0x89, 60, 0])
        XCTAssertThrowsError(try NoteScheduler(channel: 17))
        XCTAssertThrowsError(try scheduler.trigger(note: 128, velocity: 100, duration: 1, at: 0))
        XCTAssertThrowsError(try scheduler.trigger(note: 60, velocity: 0, duration: 1, at: 0))
    }

    private func on(_ note: UInt8, _ velocity: UInt8) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: .noteOn, channel: 10, note: note, velocity: velocity)
    }

    private func on(_ note: Int, _ velocity: Int) -> ScheduledMIDIEvent {
        on(UInt8(note), UInt8(velocity))
    }

    private func off(_ note: UInt8) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: .noteOff, channel: 10, note: note, velocity: 0)
    }

    private func off(_ note: Int) -> ScheduledMIDIEvent { off(UInt8(note)) }
}

final class MIDIEventDeliveryTests: XCTestCase {
    func testFailureAttemptsLaterNoteOffsSkipsLaterNoteOnsAndPropagatesFirstError() {
        enum SinkFailure: Error, Equatable { case first, second }
        let events = [off(50), on(51), off(52), on(53)]
        var attempted: [ScheduledMIDIEvent] = []

        XCTAssertThrowsError(try MIDIEventDelivery.sendBestEffort(events) { event in
            attempted.append(event)
            if event == off(50) { throw SinkFailure.first }
            if event == off(52) { throw SinkFailure.second }
        }) { error in
            XCTAssertEqual(error as? SinkFailure, .first)
        }
        XCTAssertEqual(attempted, [off(50), off(52)])
    }

    func testNoteOnFailureStillAttemptsLaterNoteOffs() {
        enum SinkFailure: Error { case unavailable }
        let events = [on(50), off(51), on(52), off(53)]
        var attempted: [ScheduledMIDIEvent] = []

        XCTAssertThrowsError(try MIDIEventDelivery.sendBestEffort(events) { event in
            attempted.append(event)
            if event == on(50) { throw SinkFailure.unavailable }
        })
        XCTAssertEqual(attempted, [on(50), off(51), off(53)])
    }

    private func on(_ note: Int) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: .noteOn, channel: 10, note: UInt8(note), velocity: 100)
    }

    private func off(_ note: Int) -> ScheduledMIDIEvent {
        ScheduledMIDIEvent(kind: .noteOff, channel: 10, note: UInt8(note), velocity: 0)
    }
}
