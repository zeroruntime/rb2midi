import DrumCore
import RB2MidiAppCore
import SwiftUI

/// One-octave piano with octave arrows plus a numeric/name entry field.
struct NotePicker: View {
    let pad: DrumPad
    let currentNote: Int?
    let onChoose: (Int?) -> Void

    @State private var octave: Int
    @State private var entry: String
    @State private var entryInvalid = false

    init(pad: DrumPad, currentNote: Int?, onChoose: @escaping (Int?) -> Void) {
        self.pad = pad
        self.currentNote = currentNote
        self.onChoose = onChoose
        _octave = State(initialValue: currentNote.map(NoteNaming.octave(of:)) ?? 1)
        _entry = State(initialValue: currentNote.map(String.init) ?? "")
    }

    private static let whiteKeys = [0, 2, 4, 5, 7, 9, 11]
    private static let blackKeys: [(pitch: Int, slot: Double)] = [(1, 1), (3, 2), (6, 4), (8, 5), (10, 6)]
    private let keyWidth: CGFloat = 26
    private let keyHeight: CGFloat = 92

    var body: some View {
        VStack(spacing: 10) {
            Text("\(Theme.title(pad)) note").panelLabel(size: 13)
            HStack(spacing: 10) {
                Button { octave -= 1 } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(MetalButtonStyle())
                    .disabled(octave <= NoteNaming.octaveRange.lowerBound)
                    .accessibilityLabel("Lower octave")
                Text("Octave \(octave)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundColor(Theme.label)
                    .frame(width: 80)
                Button { octave += 1 } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(MetalButtonStyle())
                    .disabled(octave >= NoteNaming.octaveRange.upperBound)
                    .accessibilityLabel("Higher octave")
            }
            keyboard
            HStack(spacing: 6) {
                Text("MIDI note or name").font(.system(size: 11)).foregroundColor(Theme.secondaryLabel)
                TextField("e.g. 46 or A#1", text: $entry, onCommit: commitEntry)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .accessibilityLabel("MIDI note number or name")
                Button("Set", action: commitEntry)
                    .buttonStyle(CyanButtonStyle())
            }
            if entryInvalid {
                Text("Enter 0\u{2013}127 or a name from C-2 to G8 (60 = C3).")
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 1, green: 0.6, blue: 0.5))
            }
            Button("Disable Pad (Note1 = -1)") { onChoose(nil) }
                .buttonStyle(MetalButtonStyle())
                .disabled(currentNote == nil)
        }
        .padding(14)
        .background(LinearGradient(colors: [Theme.panelTop, Theme.panelBottom], startPoint: .top, endPoint: .bottom))
    }

    private var keyboard: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(Self.whiteKeys, id: \.self) { pitch in
                    key(pitch: pitch, black: false)
                }
            }
            ForEach(Self.blackKeys, id: \.pitch) { key in
                self.key(pitch: key.pitch, black: true)
                    .offset(x: CGFloat(key.slot) * keyWidth - keyWidth * 0.32)
            }
        }
        .frame(width: keyWidth * 7, height: keyHeight, alignment: .topLeading)
        .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
    }

    @ViewBuilder
    private func key(pitch: Int, black: Bool) -> some View {
        let note = NoteNaming.note(pitchClass: pitch, octave: octave)
        let selected = note != nil && note == currentNote
        let base: Color = black ? Color(white: 0.08) : Color(red: 0.93, green: 0.92, blue: 0.78)
        Button {
            if let note { onChoose(note) }
        } label: {
            ZStack(alignment: .bottom) {
                Rectangle().fill(selected ? Theme.cyan : base)
                Rectangle().stroke(Color.black.opacity(0.8), lineWidth: 1)
                if !black, pitch == 0 {
                    Text("C\(octave)")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.black.opacity(0.7))
                        .padding(.bottom, 4)
                }
            }
            .frame(width: black ? keyWidth * 0.64 : keyWidth, height: black ? keyHeight * 0.6 : keyHeight)
            .opacity(note == nil ? 0.3 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(note == nil)
        .accessibilityLabel(note.flatMap { NoteNaming.name(for: $0).map { "\($0), MIDI \(note!)" } } ?? "Unavailable")
    }

    private func commitEntry() {
        guard let note = NoteNaming.parse(entry) else {
            entryInvalid = true
            return
        }
        entryInvalid = false
        octave = NoteNaming.octave(of: note)
        onChoose(note)
    }
}
