import RB2MidiAppCore
import SwiftUI

/// Root window content, following the original's hierarchy: session bar,
/// pad header, metal editor panel, and four strips.
struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    let openAction: () -> Void

    static let size = CGSize(width: 600, height: 470)
    static let bannerHeight: CGFloat = 66

    /// Content size, taller while an issue banner is shown so nothing is covered.
    @MainActor
    static func size(for model: AppModel) -> CGSize {
        CGSize(width: size.width, height: size.height + (IssueBanner.isVisible(for: model) ? bannerHeight : 0))
    }

    var body: some View {
        VStack(spacing: 0) {
            SessionBar()
            if IssueBanner.isVisible(for: model) {
                IssueBanner(openAction: openAction)
                    .frame(height: Self.bannerHeight)
            }
            PadHeader()
            EditorPanel()
                .frame(height: 226)
            PadStrips()
                .frame(maxHeight: .infinity)
        }
        .frame(width: Self.size(for: model).width, height: Self.size(for: model).height)
        .background(Theme.mixerBase)
    }
}

/// Restore, edit, and session errors, with recovery actions.
struct IssueBanner: View {
    @EnvironmentObject private var model: AppModel
    let openAction: () -> Void

    @MainActor
    static func isVisible(for model: AppModel) -> Bool {
        model.restoreIssue != nil || model.editError != nil || model.sessionState.isError
    }

    var body: some View {
        if let issue = model.restoreIssue {
            banner(icon: "doc.badge.ellipsis",
                   text: "Couldn\u{2019}t reopen \u{201C}\(issue.fileName)\u{201D}: \(issue.message)\nShowing an untitled defaults preset; the original file was not changed.") {
                Button("Try Again") { model.retryRestore() }.buttonStyle(MetalButtonStyle())
                    .disabled(model.routingLocked)
                Button("Open\u{2026}", action: openAction).buttonStyle(MetalButtonStyle())
                    .disabled(model.routingLocked)
                Button("Dismiss") { model.dismissRestoreIssue() }.buttonStyle(MetalButtonStyle())
            }
            .help(issue.path)
        } else if let message = model.editError {
            banner(icon: "exclamationmark.triangle.fill", text: "Edit not applied: \(message)") {
                Button("Dismiss") { model.dismissEditError() }.buttonStyle(MetalButtonStyle())
            }
        } else if model.sessionState.isError {
            banner(icon: "exclamationmark.octagon.fill", text: "\(model.sessionState.title): \(model.sessionState.detail)") {
                Button("Dismiss") { model.dismissSessionError() }.buttonStyle(MetalButtonStyle())
            }
        }
    }

    private func banner<Buttons: View>(icon: String, text: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(.orange)
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { buttons() }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.24, green: 0.09, blue: 0.07))
        .overlay(Rectangle().fill(Color.orange.opacity(0.7)).frame(height: 1), alignment: .bottom)
        .accessibilityElement(children: .contain)
    }
}
