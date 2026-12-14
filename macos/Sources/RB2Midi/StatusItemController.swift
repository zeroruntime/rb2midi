import AppKit
import RB2MidiAppCore

/// The menu bar icon: reflects the session state and flashes briefly on hits.
/// Its menu is built by `MainMenuController`, which owns the shared actions.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private var flashing = false
    private var state: SessionState = .stopped

    init(menu: NSMenu) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = menu
        statusItem.button?.setAccessibilityLabel("RB2Midi")
        update(state: .stopped)
    }

    func update(state: SessionState) {
        self.state = state
        render()
    }

    /// Briefly shows the "hit" glyph.
    func flash() {
        flashing = true
        render()
        flashGeneration &+= 1
        let generation = flashGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            // Only the latest hit ends the flash, so rapid hits keep it lit.
            guard let self, self.flashGeneration == generation else { return }
            self.flashing = false
            self.render()
        }
    }
    private var flashGeneration = 0

    private func render() {
        guard let button = statusItem.button else { return }
        let symbol: String
        switch state {
        case .stopped: symbol = "music.note"
        case .listening, .controllerDisconnected: symbol = "waveform"
        case .controllerConnected: symbol = "music.note"
        case .accessDenied, .inputError, .outputError: symbol = "exclamationmark.triangle"
        }
        let name = (flashing && state == .controllerConnected) ? "music.quarternote.3" : symbol
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: "RB2Midi: \(state.title)") {
            image.isTemplate = true
            button.image = image
            button.title = ""
        } else {
            button.image = nil
            button.title = "\u{266A}"
        }
        button.appearsDisabled = (state == .stopped)
    }
}
