import AppKit
import DrumCore
import RB2MidiAppCore
import SwiftUI

/// Four equal vertical strips in Red/Yellow/Blue/Green order. Each fader edits
/// that pad's NoteVolume1 (the same value as the Volume knob); the light
/// flashes for every decoded physical hit.
struct PadStrips: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(DrumPad.allCases, id: \.self) { pad in
                PadStrip(pad: pad, activity: model.activity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.mixerBase)
        .overlay(Rectangle().fill(Color.black).frame(height: 1), alignment: .top)
    }
}

struct PadStrip: View {
    @EnvironmentObject private var model: AppModel
    let pad: DrumPad
    @ObservedObject var activity: PadActivity

    var body: some View {
        let selected = model.selectedPad == pad
        let note = model.note(for: pad)
        let volume = model.volume(for: pad)
        let velocity = model.velocity(for: pad)

        VStack(spacing: 5) {
            HStack(spacing: 6) {
                HitLight(pad: pad, count: activity.count(for: pad))
                Text(note.flatMap(NoteNaming.name(for:)) ?? "Off")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(note == nil ? Color(white: 0.55) : Theme.label)
                Spacer(minLength: 0)
                Text(velocity.map { "vel \($0)" } ?? (note == nil ? "disabled" : "muted"))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundColor(velocity == nil ? Color(red: 1, green: 0.65, blue: 0.45) : Theme.secondaryLabel)
            }
            .padding(.horizontal, 8)

            VerticalFader(title: "\(Theme.title(pad)) volume",
                          value: volume,
                          accessibilityValueText: "\(AppModel.volumePercent(volume)) percent") {
                model.setVolume($0, for: pad)
            }
            .frame(maxHeight: .infinity)

            Button { model.select(pad) } label: {
                HStack(spacing: 5) {
                    Circle().fill(Theme.accent(pad)).frame(width: 7, height: 7)
                    Text(Theme.shortTitle(pad))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(StripButtonStyle(selected: selected))
            .padding(.horizontal, 8)
            .accessibilityLabel("Edit \(Theme.title(pad))")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("Edit \(Theme.title(pad)) (does not send a note)")
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            Theme.texture("mixerpanelbg",
                          fallback: LinearGradient(colors: [Color(white: 0.2), Color(white: 0.1)],
                                                   startPoint: .top, endPoint: .bottom))
                .overlay(Rectangle().fill(Theme.accent(pad)).frame(height: 2).opacity(0.75), alignment: .top)
        )
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(
            RoundedRectangle(cornerRadius: 3)
                .stroke(selected ? Theme.cyan : Color.black.opacity(0.8), lineWidth: selected ? 2 : 1)
        )
    }
}

struct StripButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(selected ? Theme.cyanText : .white)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(selected
                          ? LinearGradient(colors: [Theme.cyanBright, Theme.cyan], startPoint: .top, endPoint: .bottom)
                          : LinearGradient(colors: [Color(white: 0.40), Color(white: 0.22)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(selected ? Color.white.opacity(0.9) : Color.black, lineWidth: 1))
            .brightness(configuration.isPressed ? -0.12 : 0)
    }
}

/// Brief activity light. Each change of `count` restarts the flash.
struct HitLight: View {
    let pad: DrumPad
    let count: Int
    @State private var lit = false
    @State private var flashID = 0

    var body: some View {
        Circle()
            .fill(lit ? Theme.accent(pad) : Theme.accent(pad).opacity(0.18))
            .overlay(Circle().stroke(Color.black.opacity(0.8), lineWidth: 1))
            .overlay(Circle().fill(Color.white.opacity(lit ? 0.55 : 0)).frame(width: 4, height: 4).offset(x: -2, y: -2))
            .shadow(color: lit ? Theme.accent(pad) : .clear, radius: lit ? 6 : 0)
            .frame(width: 13, height: 13)
            .onChange(of: count) { _ in flash() }
            .accessibilityHidden(true)
    }

    private func flash() {
        flashID += 1
        let id = flashID
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { lit = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            guard id == flashID else { return }
            withAnimation(.easeOut(duration: 0.18)) { lit = false }
        }
    }
}

/// Vertical fader with a silver thumb; drag, arrow keys (Option = fine), and
/// accessibility adjustment.
struct VerticalFader: View {
    let title: String
    let value: Double
    let accessibilityValueText: String
    let onChange: (Double) -> Void

    @FocusState private var isFocused: Bool
    @State private var dragStart: Double?
    private let thumbHeight: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            let travel = max(1, proxy.size.height - thumbHeight)
            let thumbY = (1 - value) * travel
            ZStack(alignment: .top) {
                // Scale ticks.
                VStack(spacing: 0) {
                    ForEach(0..<11) { index in
                        Rectangle()
                            .fill(Color.white.opacity(index % 5 == 0 ? 0.35 : 0.15))
                            .frame(width: index % 5 == 0 ? 30 : 20, height: 1)
                        if index < 10 { Spacer(minLength: 0) }
                    }
                }
                .padding(.vertical, thumbHeight / 2)
                // Slot.
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .frame(width: 6)
                    .padding(.vertical, thumbHeight / 2 - 2)
                // Thumb.
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.silver)
                    .overlay(Rectangle().fill(Color.black.opacity(0.75)).frame(height: 2))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(isFocused ? Theme.focusRing : Color.black.opacity(0.8),
                                                                       lineWidth: isFocused ? 3 : 1))
                    .shadow(color: .black.opacity(0.6), radius: 1.5, x: 0, y: 1.5)
                    .frame(width: 32, height: thumbHeight)
                    .offset(y: thumbY)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isFocused = true
                        let start = dragStart ?? value
                        if dragStart == nil { dragStart = start }
                        let scale = NSEvent.modifierFlags.contains(.option) ? 0.1 : 1.0
                        let delta = -Double(gesture.translation.height / travel) * scale
                        onChange(min(1, max(0, start + delta)))
                    }
                    .onEnded { _ in dragStart = nil }
            )
        }
        .frame(width: 44)
        .focusable()
        .focused($isFocused)
        .onMoveCommand { direction in
            let amount = NSEvent.modifierFlags.contains(.option) ? 0.001 : 0.01
            switch direction {
            case .up, .right: onChange(min(1, value + amount))
            case .down, .left: onChange(max(0, value - amount))
            @unknown default: break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(1, value + 0.01))
            case .decrement: onChange(max(0, value - 0.01))
            @unknown default: break
            }
        }
        .help("\(title): drag, or use the arrow keys (Option for fine steps)")
    }
}
