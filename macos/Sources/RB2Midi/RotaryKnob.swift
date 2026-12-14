import AppKit
import SwiftUI

/// Silver rotary control with drag, keyboard, focus, and accessibility.
/// Drag vertically (up increases); hold Option for fine adjustment. Arrow
/// keys step by `step`; with Option by `fineStep`.
struct RotaryKnob: View {
    let title: String
    let value: Double // 0...1
    let accessibilityValueText: String
    var step: Double = 0.01
    var fineStep: Double = 0.001
    var size: CGFloat = 52
    let onChange: (Double) -> Void

    @FocusState private var isFocused: Bool
    @State private var dragStart: Double?

    private static let sweep = 270.0

    var body: some View {
        let angle = -Self.sweep / 2 + Self.sweep * value
        ZStack {
            // Value arc around the knob.
            Circle()
                .trim(from: 0, to: Self.sweep / 360)
                .stroke(Color.black.opacity(0.45), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(90 + (360 - Self.sweep) / 2))
                .frame(width: size + 10, height: size + 10)
            Circle()
                .trim(from: 0, to: Self.sweep / 360 * value)
                .stroke(Theme.cyan, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(90 + (360 - Self.sweep) / 2))
                .frame(width: size + 10, height: size + 10)
            // Body.
            Circle()
                .fill(Color.black.opacity(0.55))
                .frame(width: size, height: size)
                .offset(y: 1.5)
                .blur(radius: 1.5)
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.97), Color(white: 0.72), Color(white: 0.45)],
                                     center: UnitPoint(x: 0.38, y: 0.3), startRadius: 1, endRadius: size * 0.7))
                .overlay(Circle().stroke(Color.black.opacity(0.75), lineWidth: 1.2))
                .overlay(Circle().inset(by: 4).stroke(Color.white.opacity(0.35), lineWidth: 1))
                .frame(width: size, height: size)
            // Position indicator.
            Capsule()
                .fill(Color(white: 0.08))
                .frame(width: 3.5, height: size * 0.28)
                .offset(y: -size * 0.27)
                .rotationEffect(.degrees(angle))
                .frame(width: size, height: size)
        }
        .overlay(
            Circle()
                .stroke(Theme.focusRing, lineWidth: 3)
                .frame(width: size + 17, height: size + 17)
                .opacity(isFocused ? 1 : 0)
        )
        .frame(width: size + 18, height: size + 18)
        .contentShape(Rectangle())
        .focusable()
        .focused($isFocused)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    isFocused = true
                    let start = dragStart ?? value
                    if dragStart == nil { dragStart = start }
                    let fine = NSEvent.modifierFlags.contains(.option)
                    let perPoint = fine ? 1.0 / 1500 : 1.0 / 150
                    let delta = Double(-gesture.translation.height + gesture.translation.width * 0.25) * perPoint
                    onChange(min(1, max(0, start + delta)))
                }
                .onEnded { _ in dragStart = nil }
        )
        .onMoveCommand { direction in
            let amount = NSEvent.modifierFlags.contains(.option) ? fineStep : step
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
            case .increment: onChange(min(1, value + step))
            case .decrement: onChange(max(0, value - step))
            @unknown default: break
            }
        }
        .help("\(title): drag up or down, or use the arrow keys. Hold Option for fine adjustment.")
    }
}
