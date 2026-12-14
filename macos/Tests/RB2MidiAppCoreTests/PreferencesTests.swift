@testable import DrumCore
@testable import RB2MidiAppCore
import XCTest

@MainActor
final class PreferencesTests: AppModelTestCase {
    func testOutputSelectionStorageRoundTrip() {
        XCTAssertEqual(OutputSelection(storageValue: OutputSelection.virtualSource.storageValue), .virtualSource)
        XCTAssertEqual(OutputSelection(storageValue: OutputSelection.destination("IAC Bus 1").storageValue),
                       .destination("IAC Bus 1"))
        XCTAssertEqual(OutputSelection(storageValue: "destination:a:b"), .destination("a:b"))
        XCTAssertNil(OutputSelection(storageValue: "destination:"))
        XCTAssertNil(OutputSelection(storageValue: "bogus"))
    }

    func testDefaultsAndInvalidStoredValuesFallBack() {
        XCTAssertEqual(preferences.channel, 10)
        XCTAssertEqual(preferences.baseVelocity, 100)
        XCTAssertEqual(preferences.selectedPad, .red)
        XCTAssertEqual(preferences.output, .virtualSource)
        XCTAssertNil(preferences.lastPresetPath)
        XCTAssertEqual(preferences.recentFiles, [])

        defaults.set(0, forKey: AppPreferences.Key.channel)
        defaults.set(500, forKey: AppPreferences.Key.baseVelocity)
        defaults.set("Cymbal", forKey: AppPreferences.Key.selectedPad)
        defaults.set("nonsense", forKey: AppPreferences.Key.output)
        XCTAssertEqual(preferences.channel, 10)
        XCTAssertEqual(preferences.baseVelocity, 100)
        XCTAssertEqual(preferences.selectedPad, .red)
        XCTAssertEqual(preferences.output, .virtualSource)
    }

    func testModelPersistsRoutingAndSelection() {
        let model = makeModel()
        model.setChannel(16)
        model.setChannel(17) // ignored
        model.setBaseVelocity(0) // clamped
        XCTAssertEqual(model.baseVelocity, 1)
        model.setBaseVelocity(200)
        XCTAssertEqual(model.baseVelocity, 127)
        model.setBaseVelocity(64)
        model.select(.yellow)
        model.setOutput(.destination("Drum Synth"))

        let restored = makeModel()
        XCTAssertEqual(restored.channel, 16)
        XCTAssertEqual(restored.baseVelocity, 64)
        XCTAssertEqual(restored.selectedPad, .yellow)
        XCTAssertEqual(restored.output, .destination("Drum Synth"))
        XCTAssertEqual(restored.routingSummary, "Drum Synth (unavailable) \u{00B7} Ch 16 \u{00B7} Vel 64")
        XCTAssertEqual(restored.sessionState, .stopped)
    }

    func testRoutingSummaryLabelsDistinguishOutputs() {
        factory.destinations = ["IAC Bus 1"]
        let model = makeModel()
        XCTAssertEqual(model.routingSummary, "RB2MIDI (virtual source) \u{00B7} Ch 10 \u{00B7} Vel 100")
        model.setOutput(.destination("IAC Bus 1"))
        XCTAssertEqual(model.outputLabel, "IAC Bus 1 (destination)")
    }

    func testRecentFileHelperMovesToFrontAndCaps() {
        for index in 0..<15 { preferences.noteRecent("/tmp/\(index).xml") }
        XCTAssertEqual(preferences.recentFiles.count, AppPreferences.maximumRecentFiles)
        XCTAssertEqual(preferences.recentFiles.first, "/tmp/14.xml")
        preferences.noteRecent("/tmp/10.xml")
        XCTAssertEqual(preferences.recentFiles.first, "/tmp/10.xml")
        XCTAssertEqual(preferences.recentFiles.filter { $0 == "/tmp/10.xml" }.count, 1)
    }
}
