@testable import DrumCore
@testable import RB2MidiAppCore
import XCTest

@MainActor
final class AppModelDocumentTests: AppModelTestCase {
    private func lines(_ url: URL) throws -> [String] {
        String(decoding: try Data(contentsOf: url), as: UTF8.self).components(separatedBy: "\n")
    }

    // MARK: Startup and restore

    func testStartupWithoutPreferencesIsStoppedUntitledDefaults() {
        let model = makeModel()
        XCTAssertEqual(model.sessionState, .stopped)
        XCTAssertFalse(model.isRunning)
        XCTAssertTrue(factory.sessions.isEmpty, "startup must not create a session")
        XCTAssertNil(model.documentURL)
        XCTAssertEqual(model.windowTitle, "Untitled")
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(model.preset, PresetDocument.newFromDefaults().preset)
        XCTAssertEqual(model.channel, 10)
        XCTAssertEqual(model.baseVelocity, 100)
        XCTAssertEqual(model.selectedPad, .red)
        XCTAssertEqual(model.output, .virtualSource)
        XCTAssertNil(model.restoreIssue)
    }

    func testRestoresDocumentAndSettingsIntoStoppedState() throws {
        let url = try copyOfRepoPreset("myset.xml")
        preferences.lastPresetPath = url.path
        preferences.channel = 3
        preferences.baseVelocity = 90
        preferences.selectedPad = .green
        preferences.output = .destination("Synth")
        factory.destinations = ["Synth"]

        let model = makeModel()
        XCTAssertEqual(model.documentURL, url)
        XCTAssertEqual(model.windowTitle, "myset")
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(model.channel, 3)
        XCTAssertEqual(model.baseVelocity, 90)
        XCTAssertEqual(model.selectedPad, .green)
        XCTAssertEqual(model.output, .destination("Synth"))
        XCTAssertTrue(model.outputIsAvailable)
        XCTAssertEqual(model.outputLabel, "Synth (destination)")
        XCTAssertEqual(model.sessionState, .stopped)
        XCTAssertTrue(factory.sessions.isEmpty)
    }

    func testMissingRestoredFileShowsIssueWithoutSubstitutingOrWriting() {
        let missing = tempDirectory.appendingPathComponent("gone.xml")
        preferences.lastPresetPath = missing.path
        let model = makeModel()

        XCTAssertEqual(model.restoreIssue?.path, missing.path)
        XCTAssertEqual(model.restoreIssue?.fileName, "gone.xml")
        XCTAssertEqual(model.restoreIssue?.message, "the file was not found.")
        XCTAssertNil(model.documentURL, "the defaults document is untitled, not the missing file")
        XCTAssertEqual(model.preset, PresetDocument.newFromDefaults().preset)
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(preferences.lastPresetPath, missing.path, "the remembered path is kept for a later retry")
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))

        XCTAssertFalse(model.retryRestore())
        XCTAssertNotNil(model.restoreIssue)
    }

    func testRetryRestoreSucceedsOnceFileReturns() throws {
        let url = tempDirectory.appendingPathComponent("later.xml")
        preferences.lastPresetPath = url.path
        let model = makeModel()
        XCTAssertNotNil(model.restoreIssue)
        try writePresetFixture(to: url)
        XCTAssertTrue(model.retryRestore())
        XCTAssertNil(model.restoreIssue)
        XCTAssertEqual(model.documentURL, url)
    }

    func testInvalidRestoredFileShowsIssue() throws {
        let url = tempDirectory.appendingPathComponent("bad.xml")
        try Data("<Settings><RedPad>".utf8).write(to: url)
        preferences.lastPresetPath = url.path
        let model = makeModel()
        XCTAssertNotNil(model.restoreIssue)
        XCTAssertNotEqual(model.restoreIssue?.message, "the file was not found.")
        XCTAssertNil(model.documentURL)
        XCTAssertEqual(try Data(contentsOf: url), Data("<Settings><RedPad>".utf8), "invalid file untouched")
    }

    // MARK: Corpus

    func testRepositoryCorpusOpensWithoutChangingAnything() throws {
        // Only defaults.xml is tracked; personal presets are checked when present locally.
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.repoRoot.appendingPathComponent("defaults.xml").path),
                      "missing defaults.xml")
        let names = ["defaults.xml"] + ["myset.xml", "myset2.xml", "myset3.xml", "myset4.xml",
                                        "myset4b worship with claves.xml", "myset4b worship.xml", "myset4b.xml",
                                        "mysetpraises5.xml", "praisesclap.xml"]
            .filter { FileManager.default.fileExists(atPath: Self.repoRoot.appendingPathComponent($0).path) }
        let model = makeModel()
        for name in names {
            let url = try copyOfRepoFile(name)
            let original = try Data(contentsOf: url)
            XCTAssertTrue(model.open(url), name)
            XCTAssertFalse(model.isDirty, name)
            // Reading every display value must not change the document.
            for pad in DrumPad.allCases {
                _ = NoteNaming.label(for: model.note(for: pad))
                _ = LengthConversion.label(forNormalized: model.lengthNormalized(for: pad))
                _ = AppModel.volumePercent(model.volume(for: pad))
                _ = model.velocity(for: pad)
            }
            XCTAssertFalse(model.isDirty, name)
            XCTAssertEqual(try model.document.data(), original, name)
            XCTAssertEqual(try Data(contentsOf: url), original, name)
        }
        XCTAssertTrue(dialogs.errors.isEmpty, dialogs.errors.joined(separator: "\n"))
    }

    // MARK: Editing

    func testKnobFaderAndVelocityShareOneDocumentValue() throws {
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        model.setVolume(0.5, for: .red) // e.g. the Red strip fader
        XCTAssertEqual(model.volume(for: .red), 0.5) // the Volume knob reads the same value
        XCTAssertEqual(model.document.preset[.red].noteVolume, 0.5)
        XCTAssertEqual(model.velocity(for: .red), 50)
        XCTAssertTrue(model.isDirty)
        XCTAssertEqual(model.windowTitle, "test \u{2014} Edited")

        model.setVolume(0.25, for: .red) // e.g. the knob
        XCTAssertEqual(model.volume(for: .red), 0.25)
        XCTAssertEqual(model.velocity(for: .red), 25)

        model.setBaseVelocity(80)
        XCTAssertEqual(model.velocity(for: .red), 20)
        XCTAssertNil(model.velocity(for: .yellow), "disabled pad sends nothing")
        XCTAssertNil(model.velocity(for: .green), "zero volume is silent")

        model.setVolume(1.7, for: .blue)
        XCTAssertEqual(model.volume(for: .blue), 1, "clamped")
        model.setVolume(.nan, for: .blue)
        XCTAssertEqual(model.volume(for: .blue), 1, "ignored")
    }

    func testDisplayRoundingNeverDirties() throws {
        let model = makeModel()
        XCTAssertTrue(model.open(try copyOfRepoPreset("defaults.xml")))
        for pad in DrumPad.allCases {
            XCTAssertTrue(model.setLength(seconds: model.lengthSeconds(for: pad), for: pad))
            model.setVolume(model.volume(for: pad), for: pad)
            model.setLength(normalized: model.lengthNormalized(for: pad), for: pad)
            model.setNote(model.note(for: pad), for: pad)
        }
        XCTAssertFalse(model.isDirty)

        // A stored 0.5 displays as 0.607 s; typing 0.607 keeps 0.5 exactly.
        model.setLength(normalized: 0.5, for: .red)
        let edited = try model.document.data()
        XCTAssertTrue(model.setLength(seconds: 0.607, for: .red))
        XCTAssertEqual(model.lengthNormalized(for: .red), 0.5)
        XCTAssertEqual(try model.document.data(), edited)
    }

    func testLengthSecondsEntryConvertsClampsAndRejects() throws {
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        XCTAssertTrue(model.setLength(seconds: 0.2, for: .blue))
        XCTAssertEqual(model.lengthNormalized(for: .blue), 0.278112, accuracy: 1e-6)
        XCTAssertEqual(model.lengthSeconds(for: .blue), 0.2)
        XCTAssertTrue(model.setLength(seconds: 100, for: .blue))
        XCTAssertEqual(model.lengthNormalized(for: .blue), 1)
        XCTAssertTrue(model.setLength(seconds: 0.01, for: .blue))
        XCTAssertEqual(model.lengthNormalized(for: .blue), 0)
        XCTAssertFalse(model.setLength(seconds: 0, for: .blue))
        XCTAssertFalse(model.setLength(seconds: -1, for: .blue))
        XCTAssertFalse(model.setLength(seconds: .nan, for: .blue))
        XCTAssertEqual(model.lengthNormalized(for: .blue), 0)
    }

    func testNoteSteppingClearingAndReenabling() throws {
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        model.stepNote(by: 1, for: .red)
        XCTAssertEqual(model.note(for: .red), 39)
        model.setNote(127, for: .red)
        model.stepNote(by: 1, for: .red)
        XCTAssertEqual(model.note(for: .red), 127)
        model.setNote(0, for: .red)
        model.stepNote(by: -1, for: .red)
        XCTAssertEqual(model.note(for: .red), 0)

        model.setNote(nil, for: .red)
        XCTAssertNil(model.note(for: .red))
        model.stepNote(by: 1, for: .red)
        XCTAssertNil(model.note(for: .red), "arrows do not re-enable a disabled pad")
        model.setNote(46, for: .red)
        XCTAssertEqual(model.note(for: .red), 46)

        XCTAssertNil(model.note(for: .yellow), "Note1=-1 is disabled even though Note2=2")
        model.setNote(128, for: .red)
        XCTAssertEqual(model.note(for: .red), 46)
        XCTAssertNotNil(model.editError)
    }

    // MARK: Saving

    func testEditSaveReloadChangesOnlyIntendedLines() throws {
        let url = try copyOfRepoPreset("myset.xml")
        let before = try lines(url)
        let model = makeModel()
        XCTAssertTrue(model.open(url))
        model.setNote(nil, for: .blue)
        model.setVolume(0.5, for: .blue)
        model.setLength(normalized: 0.25, for: .blue)
        XCTAssertTrue(model.save())
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(model.windowTitle, "myset")

        let after = try lines(url)
        XCTAssertEqual(before.count, after.count)
        let changed = zip(before, after).filter { $0 != $1 }.map(\.1)
        XCTAssertEqual(changed.count, 3, changed.joined(separator: "\n"))
        XCTAssertTrue(changed.contains { $0.contains("<Note1 intValue=\"-1\"/>") })
        XCTAssertTrue(changed.contains { $0.contains("<NoteVolume1 floatValue=\"0.500000\"/>") })
        XCTAssertTrue(changed.contains { $0.contains("<NoteLength1 floatValue=\"0.250000\"/>") })
        XCTAssertEqual(try DrumPreset.load(from: url), model.preset)
        XCTAssertEqual(preferences.lastPresetPath, url.path)
        XCTAssertEqual(model.recentFiles.first, url)
    }

    func testSavePreservesUnsupportedFieldsAndSecondaryNotes() throws {
        let url = try writeTestPreset()
        let model = makeModel()
        XCTAssertTrue(model.open(url))
        model.setNote(50, for: .yellow)
        XCTAssertTrue(model.save())
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        XCTAssertTrue(text.contains("<!-- test preset -->"))
        XCTAssertTrue(text.contains("<Unsupported floatValue=\"0.123456\"/>"))
        XCTAssertTrue(text.contains("<KickPedal>\n    <Note1 intValue=\"36\"/>"))
        XCTAssertEqual(text.components(separatedBy: "<Note2 intValue=\"2\"/>").count - 1, 4)
        XCTAssertEqual(try DrumPreset.load(from: url)[.yellow].note, 50)
    }

    func testSaveAsCancelledKeepsUnsavedState() throws {
        let model = makeModel()
        model.setVolume(0.5, for: .red)
        dialogs.saveURL = nil
        XCTAssertFalse(model.save(), "untitled save asks for a location")
        XCTAssertEqual(dialogs.savePanels, ["Untitled.xml"])
        XCTAssertTrue(model.isDirty)
        XCTAssertNil(model.documentURL)
    }

    func testSaveAsWritesNewFileAndRetitles() throws {
        let model = makeModel()
        model.setVolume(0.5, for: .red)
        let url = tempDirectory.appendingPathComponent("new kit.xml")
        dialogs.saveURL = url
        XCTAssertTrue(model.saveAs())
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(model.documentURL, url)
        XCTAssertEqual(model.windowTitle, "new kit")
        XCTAssertEqual(try DrumPreset.load(from: url)[.red].noteVolume, 0.5)
        XCTAssertEqual(preferences.lastPresetPath, url.path)
    }

    func testFailedWriteReportsErrorAndKeepsUnsavedState() throws {
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        model.setVolume(0.5, for: .red)
        dialogs.saveURL = tempDirectory.appendingPathComponent("missing-dir/out.xml")
        XCTAssertFalse(model.saveAs())
        XCTAssertEqual(dialogs.errors.count, 1)
        XCTAssertTrue(model.isDirty)
        XCTAssertEqual(model.documentURL?.lastPathComponent, "test.xml", "document location unchanged")
        XCTAssertEqual(model.volume(for: .red), 0.5)
    }

    func testStoreFailureKeepsUnsavedState() throws {
        struct FailingStore: PresetStore {
            func load(from url: URL) throws -> PresetDocument { try PresetDocument.load(from: url) }
            func save(_ document: inout PresetDocument, to url: URL) throws { throw CocoaError(.fileWriteNoPermission) }
        }
        let url = try writeTestPreset()
        let original = try Data(contentsOf: url)
        let model = makeModel(store: FailingStore())
        XCTAssertTrue(model.open(url))
        model.setNote(60, for: .red)
        XCTAssertFalse(model.save())
        XCTAssertTrue(model.isDirty)
        XCTAssertEqual(dialogs.errors.count, 1)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    // MARK: Unsaved-changes prompts

    func testNewWithCancelKeepsDocument() throws {
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        model.setNote(70, for: .red)
        dialogs.unsavedAnswers = [.cancel]
        XCTAssertFalse(model.newDocument())
        XCTAssertEqual(dialogs.unsavedPrompts.count, 1)
        XCTAssertEqual(model.note(for: .red), 70)
        XCTAssertTrue(model.isDirty)
        XCTAssertNotNil(model.documentURL)
    }

    func testNewWithDiscardReplacesAndClean() throws {
        let url = try writeTestPreset()
        let original = try Data(contentsOf: url)
        let model = makeModel()
        XCTAssertTrue(model.open(url))
        model.setNote(70, for: .red)
        dialogs.unsavedAnswers = [.discard]
        XCTAssertTrue(model.newDocument())
        XCTAssertNil(model.documentURL)
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(try Data(contentsOf: url), original, "discard does not write")
    }

    func testOpenWithSaveWritesThenReplaces() throws {
        let first = try writeTestPreset(named: "first.xml")
        let second = try copyOfRepoPreset("myset3.xml")
        let model = makeModel()
        XCTAssertTrue(model.open(first))
        model.setNote(70, for: .red)
        dialogs.unsavedAnswers = [.save]
        dialogs.openURL = second
        XCTAssertTrue(model.openDocument())
        XCTAssertEqual(model.documentURL, second)
        XCTAssertEqual(try DrumPreset.load(from: first)[.red].note, 70)
    }

    /// Reopening the same file with Save must show the saved contents, not the
    /// copy read before the prompt.
    func testReopenSameFileWithSaveShowsSavedContents() throws {
        let url = try writeTestPreset(named: "same.xml")
        let model = makeModel()
        XCTAssertTrue(model.open(url))
        model.setNote(70, for: .red)
        dialogs.unsavedAnswers = [.save]
        XCTAssertTrue(model.open(url))
        XCTAssertEqual(model.note(for: .red), 70)
        XCTAssertFalse(model.isDirty)
        XCTAssertEqual(try DrumPreset.load(from: url)[.red].note, 70)
    }

    func testOpenFailureLeavesDocumentIntactWithoutPrompt() throws {
        let bad = tempDirectory.appendingPathComponent("bad.xml")
        try Data("not xml".utf8).write(to: bad)
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        model.setNote(70, for: .red)
        XCTAssertFalse(model.open(bad))
        XCTAssertEqual(dialogs.errors.count, 1)
        XCTAssertTrue(dialogs.unsavedPrompts.isEmpty, "load happens before replacing anything")
        XCTAssertEqual(model.note(for: .red), 70)
        XCTAssertEqual(model.documentURL?.lastPathComponent, "test.xml")
    }

    func testOpenPanelCancelChangesNothing() throws {
        let model = makeModel()
        model.setNote(70, for: .red)
        dialogs.openURL = nil
        XCTAssertFalse(model.openDocument())
        XCTAssertEqual(dialogs.openPanels, 1)
        XCTAssertTrue(dialogs.unsavedPrompts.isEmpty)
        XCTAssertTrue(model.isDirty)
    }

    // MARK: Recent files

    func testRecentFilesOrderDedupePersistAndClear() throws {
        let model = makeModel()
        var urls: [URL] = []
        for index in 0..<12 {
            let url = try writeTestPreset(named: "kit\(index).xml")
            urls.append(url)
            XCTAssertTrue(model.open(url))
        }
        XCTAssertEqual(model.recentFiles.count, AppPreferences.maximumRecentFiles)
        XCTAssertEqual(model.recentFiles.first, urls[11])
        XCTAssertTrue(model.open(urls[5]))
        XCTAssertEqual(model.recentFiles.first, urls[5])
        XCTAssertEqual(model.recentFiles.filter { $0 == urls[5] }.count, 1)

        let restored = makeModel()
        XCTAssertEqual(restored.recentFiles, model.recentFiles)
        XCTAssertEqual(restored.documentURL, urls[5])

        model.clearRecentFiles()
        XCTAssertTrue(model.recentFiles.isEmpty)
        XCTAssertTrue(preferences.recentFiles.isEmpty)
    }
}
