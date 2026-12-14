@testable import RB2MidiAppCore
import XCTest

final class NoteNamingTests: XCTestCase {
    func testReferenceLabels() {
        XCTAssertEqual(NoteNaming.name(for: 46), "A#1")
        XCTAssertEqual(NoteNaming.name(for: 60), "C3")
        XCTAssertEqual(NoteNaming.name(for: 0), "C-2")
        XCTAssertEqual(NoteNaming.name(for: 127), "G8")
        XCTAssertEqual(NoteNaming.label(for: 46), "A#1 (46)")
        XCTAssertEqual(NoteNaming.label(for: nil), "Disabled")
        XCTAssertNil(NoteNaming.name(for: -1))
        XCTAssertNil(NoteNaming.name(for: 128))
    }

    func testOctaveBoundaries() {
        XCTAssertEqual(NoteNaming.name(for: 11), "B-2")
        XCTAssertEqual(NoteNaming.name(for: 12), "C-1")
        XCTAssertEqual(NoteNaming.name(for: 59), "B2")
        XCTAssertEqual(NoteNaming.name(for: 120), "C8")
        XCTAssertEqual(NoteNaming.octave(of: 0), -2)
        XCTAssertEqual(NoteNaming.octave(of: 127), 8)
        XCTAssertEqual(NoteNaming.note(pitchClass: 0, octave: -2), 0)
        XCTAssertEqual(NoteNaming.note(pitchClass: 10, octave: 1), 46)
        XCTAssertEqual(NoteNaming.note(pitchClass: 7, octave: 8), 127)
        XCTAssertNil(NoteNaming.note(pitchClass: 8, octave: 8), "G#8 would be MIDI 128")
        XCTAssertNil(NoteNaming.note(pitchClass: 0, octave: -3))
        XCTAssertNil(NoteNaming.note(pitchClass: 12, octave: 3))
    }

    func testSteppingClampsToMIDIRange() {
        XCTAssertEqual(NoteNaming.step(46, by: 1), 47)
        XCTAssertEqual(NoteNaming.step(46, by: -1), 45)
        XCTAssertEqual(NoteNaming.step(0, by: -1), 0)
        XCTAssertEqual(NoteNaming.step(127, by: 1), 127)
    }

    func testParsesNumbersAndNames() {
        XCTAssertEqual(NoteNaming.parse("46"), 46)
        XCTAssertEqual(NoteNaming.parse(" 0 "), 0)
        XCTAssertEqual(NoteNaming.parse("A#1"), 46)
        XCTAssertEqual(NoteNaming.parse("Bb1"), 46)
        XCTAssertEqual(NoteNaming.parse("c3"), 60)
        XCTAssertEqual(NoteNaming.parse("C-2"), 0)
        XCTAssertEqual(NoteNaming.parse("G8"), 127)
        XCTAssertNil(NoteNaming.parse("G#8"))
        XCTAssertNil(NoteNaming.parse("128"))
        XCTAssertNil(NoteNaming.parse("-1"))
        XCTAssertNil(NoteNaming.parse(""))
        XCTAssertNil(NoteNaming.parse("H2"))
        XCTAssertNil(NoteNaming.parse("C9"))
    }

    func testLengthConversionExamples() {
        XCTAssertEqual(LengthConversion.seconds(forNormalized: 0.28), 0.202)
        XCTAssertEqual(LengthConversion.seconds(forNormalized: 0.5), 0.607)
        XCTAssertEqual(LengthConversion.seconds(forNormalized: 0.606667), 1.034)
        XCTAssertEqual(LengthConversion.minimumSeconds, 0.050)
        XCTAssertEqual(LengthConversion.maximumSeconds, 7.389)
        XCTAssertEqual(LengthConversion.label(forNormalized: 0.5), "0.607 s")
    }

    func testLengthInverseAndClamping() throws {
        XCTAssertEqual(try XCTUnwrap(LengthConversion.normalized(forSeconds: 1.0)), 0.6, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(LengthConversion.normalized(forSeconds: 0.607)), 0.5, accuracy: 1e-3)
        XCTAssertEqual(LengthConversion.normalized(forSeconds: 100), 1)
        XCTAssertEqual(LengthConversion.normalized(forSeconds: 0.001), 0)
        XCTAssertNil(LengthConversion.normalized(forSeconds: 0))
        XCTAssertNil(LengthConversion.normalized(forSeconds: -1))
        XCTAssertNil(LengthConversion.normalized(forSeconds: .nan))
        XCTAssertNil(LengthConversion.normalized(forSeconds: .infinity))
        for x in stride(from: 0.0, through: 1.0, by: 0.05) {
            let seconds = LengthConversion.seconds(forNormalized: x)
            let back = try XCTUnwrap(LengthConversion.normalized(forSeconds: seconds))
            XCTAssertEqual(LengthConversion.seconds(forNormalized: back), seconds, "round trip at \(x)")
        }
    }
}
