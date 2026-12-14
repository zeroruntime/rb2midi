import AppKit
import DrumCore
import SwiftUI

/// Colors, bundled textures, and shared styles reconstructing the original
/// RB2Midi look (dark header, brushed-metal panel, cyan controls).
enum Theme {
    static let cyan = Color(red: 0.47, green: 0.87, blue: 0.97)
    static let cyanBright = Color(red: 0.62, green: 0.93, blue: 1.0)
    static let cyanText = Color(red: 0.05, green: 0.16, blue: 0.30)
    static let headerTop = Color(red: 0.30, green: 0.36, blue: 0.48)
    static let headerBottom = Color(red: 0.17, green: 0.21, blue: 0.30)
    static let panelTop = Color(red: 0.42, green: 0.43, blue: 0.41)
    static let panelBottom = Color(red: 0.24, green: 0.25, blue: 0.28)
    static let mixerBase = Color(red: 0.13, green: 0.14, blue: 0.17)
    static let sessionBar = Color(red: 0.12, green: 0.13, blue: 0.16)
    static let groupLine = Color.white.opacity(0.42)
    static let label = Color(white: 0.96)
    static let secondaryLabel = Color(white: 0.80)
    static let velocityBlue = Color(red: 0.07, green: 0.07, blue: 0.47)
    static let velocityBlueLight = Color(red: 0.16, green: 0.18, blue: 0.62)

    static func accent(_ pad: DrumPad) -> Color {
        switch pad {
        case .red: Color(red: 0.95, green: 0.25, blue: 0.22)
        case .yellow: Color(red: 0.98, green: 0.84, blue: 0.20)
        case .blue: Color(red: 0.28, green: 0.55, blue: 1.0)
        case .green: Color(red: 0.25, green: 0.85, blue: 0.35)
        }
    }

    static func title(_ pad: DrumPad) -> String {
        switch pad {
        case .red: "Red Pad"
        case .yellow: "Yellow Pad"
        case .blue: "Blue Pad"
        case .green: "Green Pad"
        }
    }

    static func shortTitle(_ pad: DrumPad) -> String {
        switch pad {
        case .red: "R Pad"
        case .yellow: "Y Pad"
        case .blue: "B Pad"
        case .green: "G Pad"
        }
    }

    /// A bundled original texture, stretched to fill. Missing resources fall back to `fallback`.
    @ViewBuilder
    static func texture(_ name: String, fallback: LinearGradient) -> some View {
        if let image = bundledImage(name) {
            Image(nsImage: image).resizable().interpolation(.high)
        } else {
            fallback
        }
    }

    static func bundledImage(_ name: String) -> NSImage? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    /// The system keyboard-focus color, used for focus rings on custom controls.
    static let focusRing = Color(nsColor: .keyboardFocusIndicatorColor)

    static let silver = LinearGradient(colors: [Color(white: 0.95), Color(white: 0.70), Color(white: 0.52)],
                                       startPoint: .top, endPoint: .bottom)
}

/// Cyan pill button like the original note/mode buttons.
struct CyanButtonStyle: ButtonStyle {
    var isActive = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(isActive ? Theme.cyanText : Color(white: 0.85))
            .padding(.horizontal, 10)
            .frame(minHeight: 26)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isActive
                          ? LinearGradient(colors: [Theme.cyanBright, Theme.cyan], startPoint: .top, endPoint: .bottom)
                          : LinearGradient(colors: [Color(white: 0.42), Color(white: 0.30)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.55), lineWidth: 1))
            .brightness(configuration.isPressed ? -0.12 : 0)
    }
}

/// Small metallic button (arrows, clear, refresh).
struct MetalButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(Color(white: 0.12))
            .padding(.horizontal, 6)
            .frame(minWidth: 26, minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 5).fill(Theme.silver))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.6), lineWidth: 1))
            .brightness(configuration.isPressed ? -0.15 : 0)
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Rounded outline group with a title, like the original's "Velocity Options" box.
struct PanelGroup: View {
    let title: String
    let content: AnyView

    init<Content: View>(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = AnyView(content())
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.label)
                .shadow(color: .black.opacity(0.6), radius: 0, x: 0, y: 1)
            content
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.groupLine, lineWidth: 1))
    }
}

extension View {
    /// Embossed label text used on the metal panel.
    func panelLabel(size: CGFloat = 12) -> some View {
        font(.system(size: size, weight: .bold))
            .foregroundColor(Theme.label)
            .shadow(color: .black.opacity(0.65), radius: 0, x: 0, y: 1)
    }
}
