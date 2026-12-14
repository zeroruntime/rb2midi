import XCTest
@testable import DrumCore

final class PresetDocumentTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func presetFiles() throws -> [URL] {
        // Only defaults.xml is tracked; personal presets are checked when present locally.
        let defaults = repoRoot.appendingPathComponent("defaults.xml")
        XCTAssertTrue(FileManager.default.fileExists(atPath: defaults.path), "missing defaults.xml")
        let personal = ["myset.xml", "myset2.xml", "myset3.xml", "myset4.xml",
                        "myset4b worship with claves.xml", "myset4b worship.xml", "myset4b.xml",
                        "mysetpraises5.xml", "praisesclap.xml"]
            .map { repoRoot.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        return [defaults] + personal
    }

    private func lines(_ data: Data) -> [String] {
        String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
    }

    private func defaultsData() throws -> Data {
        try Data(contentsOf: repoRoot.appendingPathComponent("defaults.xml"))
    }

    func testAllRepositoryPresetsRoundTripByteIdentically() throws {
        let files = try presetFiles()
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let original = try Data(contentsOf: file)
            let doc = try PresetDocument.load(from: file)
            XCTAssertEqual(try doc.data(), original, file.lastPathComponent)
            XCTAssertFalse(doc.hasUnsavedChanges)
        }
    }

    func testSingleEditChangesExactlyOneLine() throws {
        let original = try defaultsData()
        var doc = try PresetDocument(data: original)
        try doc.setNote(80, for: .blue)
        let new = try doc.data()
        let a = lines(original), b = lines(new)
        XCTAssertEqual(a.count, b.count)
        let diff = zip(a, b).filter { $0 != $1 }
        XCTAssertEqual(diff.count, 1)
        XCTAssertEqual(diff.first?.1, "    <Note1 intValue=\"80\"/>")
        XCTAssertTrue(doc.hasUnsavedChanges)
        XCTAssertEqual(try DrumPreset.parse(data: new)[.blue].note, 80)
        XCTAssertEqual(doc.preset[.blue].note, 80)
    }

    func testFloatEditsFormatAndReload() throws {
        var doc = try PresetDocument(data: try defaultsData())
        try doc.setNoteLength(0.25, for: .green)
        try doc.setNoteVolume(0.5, for: .green)
        let text = String(decoding: try doc.data(), as: UTF8.self)
        XCTAssertTrue(text.contains("<NoteLength1 floatValue=\"0.250000\"/>"))
        let reloaded = try DrumPreset.parse(data: try doc.data())
        XCTAssertEqual(reloaded[.green].noteLengthNormalized, 0.25)
        XCTAssertEqual(reloaded[.green].noteVolume, 0.5)
        XCTAssertEqual(reloaded, doc.preset)
    }

    func testDisabledNoteWritesMinusOne() throws {
        var doc = try PresetDocument(data: try defaultsData())
        try doc.setNote(nil, for: .red)
        XCTAssertTrue(String(decoding: try doc.data(), as: UTF8.self).contains("<Note1 intValue=\"-1\"/>"))
        XCTAssertNil(try DrumPreset.parse(data: try doc.data())[.red].note)
    }

    func testEditingAllTwelveFieldsLeavesOtherContentUntouched() throws {
        let original = try defaultsData()
        var doc = try PresetDocument(data: original)
        for (i, pad) in DrumPad.allCases.enumerated() {
            try doc.setNote(100 + i, for: pad)
            try doc.setNoteLength(0.1 * Double(i + 1), for: pad)
            try doc.setNoteVolume(0.2 * Double(i + 1), for: pad)
        }
        let a = lines(original), b = lines(try doc.data())
        XCTAssertEqual(a.count, b.count)
        for (x, y) in zip(a, b) where x != y {
            XCTAssertTrue(x.contains("<Note1 ") || x.contains("<NoteLength1 ") || x.contains("<NoteVolume1 "), x)
            XCTAssertTrue(y.contains("<Note1 ") || y.contains("<NoteLength1 ") || y.contains("<NoteVolume1 "), y)
        }
        XCTAssertEqual(zip(a, b).filter { $0 != $1 }.count, 12)
        let text = String(decoding: try doc.data(), as: UTF8.self)
        XCTAssertTrue(text.contains("<RedPad>\n    <VelocityInputMin floatValue=\"0.000000\"/>"))
        XCTAssertTrue(text.contains("<Note2 intValue=\"2\"/>"))
        // Everything from <Kick> onward is byte-identical.
        let suffix = { (s: String) in String(s[s.range(of: "  <Kick>")!.lowerBound...]) }
        XCTAssertEqual(suffix(text), suffix(String(decoding: original, as: UTF8.self)))
    }

    func testInvalidValuesThrowAndLeaveDocumentUnchanged() throws {
        let original = try defaultsData()
        var doc = try PresetDocument(data: original)
        let before = doc
        XCTAssertThrowsError(try doc.setNote(128, for: .red))
        XCTAssertThrowsError(try doc.setNote(-1, for: .red))
        XCTAssertThrowsError(try doc.setNoteLength(1.5, for: .red))
        XCTAssertThrowsError(try doc.setNoteLength(-0.1, for: .red))
        XCTAssertThrowsError(try doc.setNoteVolume(.nan, for: .red))
        XCTAssertThrowsError(try doc.setNoteVolume(.infinity, for: .red))
        XCTAssertEqual(doc, before)
        XCTAssertEqual(try doc.data(), original)
    }

    func testSettingSameValueLeavesBytesIdentical() throws {
        let original = try defaultsData()
        var doc = try PresetDocument(data: original)
        try doc.setNote(75, for: .red)
        try doc.setNoteVolume(0.993333, for: .red)
        try doc.setNoteLength(0.5, for: .red)
        XCTAssertEqual(try doc.data(), original)
        XCTAssertFalse(doc.hasUnsavedChanges)
    }

    func testAtomicWriteRoundTripsAndUpdatesBaseline() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PresetDocumentTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("out.xml")
        var doc = PresetDocument.newFromDefaults()
        try doc.setNote(99, for: .yellow)
        XCTAssertTrue(doc.hasUnsavedChanges)
        try doc.write(to: url)
        XCTAssertFalse(doc.hasUnsavedChanges)
        XCTAssertEqual(try Data(contentsOf: url), try doc.data())
        XCTAssertEqual(try PresetDocument.load(from: url).preset[.yellow].note, 99)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["out.xml"])
    }

    func testWriteToMissingDirectoryThrowsAndLeavesNothing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PresetDocumentTests-missing-\(UUID().uuidString)")
        var doc = PresetDocument.newFromDefaults()
        try doc.setNote(1, for: .red)
        XCTAssertThrowsError(try doc.write(to: dir.appendingPathComponent("out.xml")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        XCTAssertTrue(doc.hasUnsavedChanges)
    }

    func testNewFromDefaultsEqualsDefaultsXMLBytes() throws {
        let doc = PresetDocument.newFromDefaults()
        XCTAssertEqual(try doc.data(), try defaultsData())
        XCTAssertEqual(doc.preset[.red].note, 75)
    }

    func testEditTargetsNote1OnlyNotNote10OrNote2() throws {
        let original = String(decoding: try defaultsData(), as: UTF8.self)
        let decoyed = original.replacingOccurrences(of: "<RedPad>\n",
                                                    with: "<RedPad>\n    <Note10 intValue=\"5\"/>\n",
                                                    options: [], range: original.range(of: "<RedPad>\n"))
        var doc = try PresetDocument(data: Data(decoyed.utf8))
        try doc.setNote(60, for: .red)
        let text = String(decoding: try doc.data(), as: UTF8.self)
        XCTAssertTrue(text.contains("<Note10 intValue=\"5\"/>"))
        XCTAssertTrue(text.contains("<Note1 intValue=\"60\"/>"))
        XCTAssertTrue(text.contains("<Note2 intValue=\"2\"/>"))
        XCTAssertEqual(lines(Data(decoyed.utf8)).count, lines(try doc.data()).count)
        XCTAssertEqual(zip(lines(Data(decoyed.utf8)), lines(try doc.data())).filter { $0 != $1 }.count, 1)
    }

    func testUnlocatableAttributeThrowsAndLeavesDocumentUnchanged() throws {
        let original = String(decoding: try defaultsData(), as: UTF8.self)
        let singleQuoted = original.replacingOccurrences(of: "<Note1 intValue=\"75\"/>",
                                                         with: "<Note1 intValue='75'/>")
        XCTAssertNotEqual(singleQuoted, original)
        var doc = try PresetDocument(data: Data(singleQuoted.utf8))
        let before = doc
        XCTAssertThrowsError(try doc.setNote(60, for: .red)) { error in
            guard case PresetDocumentError.cannotLocate = error else {
                return XCTFail("expected cannotLocate, got \(error)")
            }
        }
        XCTAssertEqual(doc, before)
    }

    func testRoundedSameValueAndNegativeZeroAreHandled() throws {
        let original = try defaultsData()
        var doc = try PresetDocument(data: original)
        try doc.setNoteVolume(0.9933334, for: .red) // formats to the stored 0.993333
        XCTAssertEqual(try doc.data(), original)
        XCTAssertFalse(doc.hasUnsavedChanges)
        try doc.setNoteLength(-0.0, for: .yellow)
        let text = String(decoding: try doc.data(), as: UTF8.self)
        XCTAssertFalse(text.contains("-0.000000"))
        XCTAssertEqual(doc.preset[.yellow].noteLengthNormalized, 0)
    }
}
