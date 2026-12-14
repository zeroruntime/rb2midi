import DrumCore
import RB2MidiAppCore
import SwiftUI

/// Dark header with the selected pad name and a read-only MODE indicator.
struct PadHeader: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Theme.accent(model.selectedPad))
                .frame(width: 5, height: 24)
                .accessibilityHidden(true)
            Text(Theme.title(model.selectedPad))
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.7), radius: 0, x: 0, y: 1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text("MODE:")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
            Text("Pad")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(Theme.cyanText)
                .frame(width: 70, height: 24)
                .background(RoundedRectangle(cornerRadius: 3).fill(Theme.cyan))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.5), lineWidth: 1))
                .accessibilityLabel("Mode: Pad (read only)")
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .background(Theme.texture("toppanelbg",
                                  fallback: LinearGradient(colors: [Theme.headerTop, Theme.headerBottom],
                                                           startPoint: .top, endPoint: .bottom)))
        .overlay(Rectangle().fill(Color.black.opacity(0.6)).frame(height: 1), alignment: .bottom)
    }
}

/// Brushed-metal editor for the selected pad.
struct EditorPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            FixedVelocityPanel()
            NoteEditor()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.texture("mainpanelbg",
                                  fallback: LinearGradient(colors: [Theme.panelTop, Theme.panelBottom],
                                                           startPoint: .top, endPoint: .bottom)))
    }
}

/// Dark-blue inset showing the selected pad's fixed output velocity. This is
/// an adaptation: no velocity curve or hit-strength meter is drawn because
/// the controller does not report hit strength.
struct FixedVelocityPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let pad = model.selectedPad
        let velocity = model.velocity(for: pad)
        let percent = AppModel.volumePercent(model.volume(for: pad))
        PanelGroup("Fixed velocity") {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(colors: [Theme.velocityBlue, Color(red: 0.04, green: 0.04, blue: 0.30)],
                                             startPoint: .top, endPoint: .bottom))
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color(white: 0.75), lineWidth: 1)
                    VStack(spacing: 4) {
                        Text(velocity.map(String.init) ?? "\u{2013}")
                            .font(.system(size: 40, weight: .semibold).monospacedDigit())
                            .foregroundColor(.white)
                        Text(statusText(velocity: velocity))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color(white: 0.85))
                        Text("Base \(model.baseVelocity) \u{00D7} volume \(percent)%")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundColor(Color(red: 0.75, green: 0.80, blue: 1.0))
                    }
                }
                .frame(width: 190, height: 128)
                LevelMeter(level: Double(velocity ?? 0) / 127)
                    .frame(width: 18, height: 128)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Fixed velocity")
            .accessibilityValue(velocity.map { "MIDI velocity \($0)" } ?? statusText(velocity: nil))
            Text("Every hit uses this velocity.\nThe controller does not report hit strength.")
                .font(.system(size: 10))
                .multilineTextAlignment(.center)
                .foregroundColor(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 252)
        .frame(maxHeight: .infinity)
    }

    private func statusText(velocity: Int?) -> String {
        if velocity != nil { return "MIDI velocity" }
        return model.note(for: model.selectedPad) == nil ? "Pad disabled \u{2014} no MIDI" : "Volume 0% \u{2014} silent"
    }
}

/// Vertical segmented level display.
struct LevelMeter: View {
    let level: Double

    var body: some View {
        GeometryReader { proxy in
            let segments = 16
            let lit = Int((level * Double(segments)).rounded())
            VStack(spacing: 2) {
                ForEach((0..<segments).reversed(), id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(index < lit ? Theme.cyan : Color.white.opacity(0.08))
                }
            }
            .padding(3)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.65)))
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.6), lineWidth: 1))
        }
        .accessibilityHidden(true)
    }
}

/// Note button with arrows/clear, plus rotary Volume and Length.
struct NoteEditor: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingPicker = false
    @State private var showingLengthEntry = false

    var body: some View {
        let pad = model.selectedPad
        let note = model.note(for: pad)
        let volume = model.volume(for: pad)
        let length = model.lengthNormalized(for: pad)
        let percent = AppModel.volumePercent(volume)
        let velocity = model.velocity(for: pad)
        let lengthText = LengthConversion.label(forNormalized: length)

        PanelGroup("Note") {
            HStack(spacing: 6) {
                Button { model.stepNote(by: -1, for: pad) } label: { Image(systemName: "arrowtriangle.left.fill") }
                    .buttonStyle(MetalButtonStyle())
                    .disabled(note == nil || note == 0)
                    .accessibilityLabel("Previous note")
                    .help("One semitone down")
                Button { showingPicker = true } label: {
                    Text(NoteNaming.label(for: note))
                        .frame(minWidth: 96)
                }
                .buttonStyle(CyanButtonStyle(isActive: note != nil))
                .accessibilityLabel("Note")
                .accessibilityValue(note.map { "\(NoteNaming.name(for: $0) ?? ""), MIDI \($0)" } ?? "Disabled")
                .accessibilityHint("Opens the note picker")
                .help("Choose a note (MIDI 60 = C3)")
                .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
                    NotePicker(pad: pad, currentNote: note) { model.setNote($0, for: pad) }
                }
                Button { model.stepNote(by: 1, for: pad) } label: { Image(systemName: "arrowtriangle.right.fill") }
                    .buttonStyle(MetalButtonStyle())
                    .disabled(note == nil || note == 127)
                    .accessibilityLabel("Next note")
                    .help("One semitone up")
                Button { model.setNote(nil, for: pad) } label: { Image(systemName: "xmark") }
                    .buttonStyle(MetalButtonStyle())
                    .disabled(note == nil)
                    .accessibilityLabel("Clear note (disable pad)")
                    .help("Disable this pad (Note1 = -1)")
            }

            HStack(alignment: .top, spacing: 26) {
                VStack(spacing: 2) {
                    RotaryKnob(title: "\(Theme.title(pad)) volume",
                               value: volume,
                               accessibilityValueText: "\(percent) percent, " + (velocity.map { "velocity \($0)" } ?? "no MIDI")) {
                        model.setVolume($0, for: pad)
                    }
                    Text("Volume").panelLabel()
                    Text("\(percent)%  \u{00B7}  vel \(velocity.map(String.init) ?? "\u{2013}")")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundColor(Theme.cyanBright)
                }
                VStack(spacing: 2) {
                    RotaryKnob(title: "\(Theme.title(pad)) length",
                               value: length,
                               accessibilityValueText: lengthText.replacingOccurrences(of: " s", with: " seconds")) {
                        model.setLength(normalized: $0, for: pad)
                    }
                    Text("Length").panelLabel()
                    Button { showingLengthEntry = true } label: {
                        Text(lengthText)
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundColor(Theme.cyanBright)
                    }
                    .buttonStyle(.plain)
                    .help("Click to type a duration in seconds")
                    .accessibilityLabel("Length \(lengthText). Edit duration")
                    .popover(isPresented: $showingLengthEntry, arrowEdge: .bottom) {
                        LengthEntry(seconds: model.lengthSeconds(for: pad)) { model.setLength(seconds: $0, for: pad) }
                    }
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Precise duration entry; converts with the inverse length formula.
struct LengthEntry: View {
    @Environment(\.presentationMode) private var presentationMode
    let onCommit: (Double) -> Bool
    @State private var text: String
    @State private var invalid = false

    init(seconds: Double, onCommit: @escaping (Double) -> Bool) {
        self.onCommit = onCommit
        _text = State(initialValue: String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), seconds))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Note length (seconds)").panelLabel()
            HStack {
                TextField("seconds", text: $text, onCommit: commit)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .accessibilityLabel("Note length in seconds")
                Button("Set", action: commit).buttonStyle(CyanButtonStyle())
            }
            Text(String(format: "Range %.3f\u{2013}%.3f s", LengthConversion.minimumSeconds, LengthConversion.maximumSeconds))
                .font(.system(size: 11))
                .foregroundColor(invalid ? Color(red: 1, green: 0.6, blue: 0.5) : Theme.secondaryLabel)
        }
        .padding(14)
        .background(LinearGradient(colors: [Theme.panelTop, Theme.panelBottom], startPoint: .top, endPoint: .bottom))
    }

    private func commit() {
        let normalizedText = text.replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "s", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Double(normalizedText), onCommit(value) else {
            invalid = true
            return
        }
        invalid = false
        presentationMode.wrappedValue.dismiss()
    }
}
