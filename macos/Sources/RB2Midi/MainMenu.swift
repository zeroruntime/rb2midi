import AppKit
import DrumCore
import RB2MidiAppCore

/// Builds the menu bar: App | File | Edit | Channel | Input | Output | Window | Help.
/// Items are validated against the model each time a menu opens or a key
/// equivalent is checked; dynamic submenus are rebuilt on open.
@MainActor
final class MainMenuController: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private let model: AppModel
    private let openAction: () -> Void
    private let showWindowAction: () -> Void
    /// Called before an action that may prompt (hidden window with unsaved edits).
    private let revealForPromptAction: () -> Void
    let statusMenu = NSMenu(title: "RB2Midi")
    private let statusRecentMenu = NSMenu(title: "Open Recent")
    private let statusOutputMenu = NSMenu(title: "Output")
    /// Created once and re-added on each rebuild: a submenu may only belong
    /// to one menu item, so new items must not take over these submenus.
    private lazy var statusRecentItem: NSMenuItem = {
        let item = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        item.submenu = statusRecentMenu
        return item
    }()
    private lazy var statusOutputItem: NSMenuItem = {
        let item = NSMenuItem(title: "Output", action: nil, keyEquivalent: "")
        item.submenu = statusOutputMenu
        return item
    }()
    private let recentMenu = NSMenu(title: "Open Recent")
    private let outputMenu = NSMenu(title: "Output")
    private let channelMenu = NSMenu(title: "Channel")
    private let inputMenu = NSMenu(title: "Input")

    init(model: AppModel, openAction: @escaping () -> Void,
         showWindow: @escaping () -> Void, revealForPrompt: @escaping () -> Void) {
        self.model = model
        self.openAction = openAction
        self.showWindowAction = showWindow
        self.revealForPromptAction = revealForPrompt
        super.init()
        statusMenu.delegate = self
        statusRecentMenu.delegate = self
        statusOutputMenu.delegate = self
    }

    func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu()))
        main.addItem(submenu(fileMenu()))
        main.addItem(submenu(editMenu()))
        buildChannelMenu()
        main.addItem(submenu(channelMenu))
        buildInputMenu()
        main.addItem(submenu(inputMenu))
        outputMenu.delegate = self
        main.addItem(submenu(outputMenu))
        let window = windowMenu()
        main.addItem(submenu(window))
        NSApp.windowsMenu = window
        let help = helpMenu()
        main.addItem(submenu(help))
        NSApp.helpMenu = help
        return main
    }

    private func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private func item(_ title: String, _ action: Selector?, _ key: String = "",
                      modifiers: NSEvent.ModifierFlags = [.command], tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        item.tag = tag
        return item
    }

    // MARK: Menus

    private func appMenu() -> NSMenu {
        let menu = NSMenu(title: "RB2Midi")
        menu.addItem(item("About RB2Midi", #selector(showAbout)))
        menu.addItem(.separator())
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        services.submenu = NSMenu(title: "Services")
        NSApp.servicesMenu = services.submenu
        menu.addItem(services)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Hide RB2Midi", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(hideOthers)
        menu.addItem(NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(item("Keep Running in Menu Bar When Window Is Closed", #selector(toggleKeepRunning)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit RB2Midi", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(item("New", #selector(newDocument), "n"))
        menu.addItem(item("Open\u{2026}", #selector(openDocument), "o"))
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recentMenu.delegate = self
        recent.submenu = recentMenu
        menu.addItem(recent)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        menu.addItem(item("Save", #selector(saveDocument), "s"))
        menu.addItem(item("Save As\u{2026}", #selector(saveDocumentAs), "s", modifiers: [.command, .shift]))
        return menu
    }

    private func editMenu() -> NSMenu {
        // Standard text editing for the note, length, and velocity fields.
        let menu = NSMenu(title: "Edit")
        menu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        menu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        menu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        return menu
    }

    private func buildChannelMenu() {
        channelMenu.removeAllItems()
        for channel in 1...16 {
            channelMenu.addItem(item("Channel \(channel)", #selector(chooseChannel(_:)), tag: channel))
        }
        channelMenu.addItem(.separator())
        channelMenu.delegate = self
    }

    private func buildInputMenu() {
        inputMenu.removeAllItems()
        inputMenu.addItem(item("Start", #selector(startSession), "r"))
        inputMenu.addItem(item("Stop", #selector(stopSession), "."))
        inputMenu.addItem(.separator())
        let status = NSMenuItem(title: "Status", action: nil, keyEquivalent: "")
        status.tag = Self.statusTag
        status.isEnabled = false
        inputMenu.addItem(status)
        let device = NSMenuItem(title: "Controller: Wii RB1 drums (USB 1bad:0005)", action: nil, keyEquivalent: "")
        device.isEnabled = false
        inputMenu.addItem(device)
        inputMenu.addItem(.separator())
        for (index, pad) in DrumPad.allCases.enumerated() {
            inputMenu.addItem(item("Edit \(Theme.title(pad))", #selector(selectPad(_:)), "\(index + 1)", tag: index))
        }
        inputMenu.delegate = self
    }

    private static let statusTag = 9_001
    private func buildOutputMenu(_ outputMenu: NSMenu) {
        outputMenu.removeAllItems()
        model.refreshDestinations()
        let virtual = item(AppModel.label(for: .virtualSource), #selector(chooseOutput(_:)))
        virtual.representedObject = OutputSelection.virtualSource.storageValue
        outputMenu.addItem(virtual)
        if !model.destinationNames.isEmpty {
            outputMenu.addItem(.separator())
            let header = NSMenuItem(title: "Existing destinations", action: nil, keyEquivalent: "")
            header.isEnabled = false
            outputMenu.addItem(header)
        }
        for name in model.destinationNames {
            let entry = item(AppModel.label(for: .destination(name)), #selector(chooseOutput(_:)))
            entry.representedObject = OutputSelection.destination(name).storageValue
            outputMenu.addItem(entry)
        }
        if case .destination(let name) = model.output, !model.outputIsAvailable {
            let missing = item(AppModel.label(for: model.output, available: false), #selector(chooseOutput(_:)))
            missing.representedObject = OutputSelection.destination(name).storageValue
            outputMenu.addItem(missing)
        }
        outputMenu.addItem(item("Refresh Destinations", #selector(refreshDestinations)))
        outputMenu.addItem(.separator())
        let velocity = NSMenuItem(title: "Fixed Velocity", action: nil, keyEquivalent: "")
        let velocityMenu = NSMenu(title: "Fixed Velocity")
        var values = [40, 64, 80, 100, 110, 127]
        if !values.contains(model.baseVelocity) { values = (values + [model.baseVelocity]).sorted() }
        for value in values {
            velocityMenu.addItem(item("\(value)", #selector(chooseVelocity(_:)), tag: value))
        }
        velocity.submenu = velocityMenu
        outputMenu.addItem(velocity)
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        menu.addItem(item("Show RB2Midi Window", #selector(showWindow)))
        return menu
    }

    private func helpMenu() -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.addItem(item("RB2Midi Help", #selector(showHelp), "?"))
        return menu
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentMenu || menu === statusRecentMenu {
            menu.removeAllItems()
            for url in model.recentFiles {
                let entry = item(url.lastPathComponent, #selector(openRecent(_:)))
                entry.representedObject = url
                entry.toolTip = url.path
                menu.addItem(entry)
            }
            if !model.recentFiles.isEmpty { menu.addItem(.separator()) }
            menu.addItem(item("Clear Menu", #selector(clearRecent)))
        } else if menu === outputMenu || menu === statusOutputMenu {
            buildOutputMenu(menu)
        } else if menu === statusMenu {
            buildStatusMenu()
        } else if menu === inputMenu {
            if let status = menu.item(withTag: Self.statusTag) {
                status.title = "Status: \(model.sessionState.title)"
            }
        }
    }

    /// Rebuilt each time the menu bar icon's menu opens.
    private func buildStatusMenu() {
        let menu = statusMenu
        menu.removeAllItems()
        let status = NSMenuItem(title: "Status: \(model.sessionState.title)", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(model.isRunning
                     ? item("Stop", #selector(stopSession))
                     : item("Start", #selector(startSession)))
        menu.addItem(.separator())
        let preset = NSMenuItem(title: "Preset: \(model.documentName)", action: nil, keyEquivalent: "")
        preset.isEnabled = false
        menu.addItem(preset)
        menu.addItem(statusRecentItem)
        menu.addItem(statusOutputItem)
        menu.addItem(.separator())
        menu.addItem(item("Show RB2Midi Window", #selector(showWindow)))
        menu.addItem(item("Quit RB2Midi", #selector(quitApp)))
    }

    // MARK: Validation

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(newDocument), #selector(openDocument), #selector(openRecent(_:)):
            return true
        case #selector(clearRecent):
            return !model.recentFiles.isEmpty
        case #selector(chooseChannel(_:)):
            menuItem.state = model.channel == menuItem.tag ? .on : .off
            return true
        case #selector(chooseOutput(_:)):
            let value = menuItem.representedObject as? String
            menuItem.state = value == model.output.storageValue ? .on : .off
            return true
        case #selector(chooseVelocity(_:)):
            menuItem.state = model.baseVelocity == menuItem.tag ? .on : .off
            return true
        case #selector(toggleKeepRunning):
            menuItem.state = model.keepRunningInMenuBar ? .on : .off
            return true
        case #selector(startSession):
            return !model.isRunning
        case #selector(stopSession):
            return model.isRunning
        case #selector(selectPad(_:)):
            menuItem.state = DrumPad.allCases[menuItem.tag] == model.selectedPad ? .on : .off
            return true
        default:
            return true
        }
    }

    // MARK: Actions

    @objc private func newDocument() { model.newDocument() }
    @objc private func openDocument() { openAction() }
    @objc private func showWindow() { showWindowAction() }
    @objc private func quitApp() { NSApp.terminate(nil) }
    @objc private func toggleKeepRunning() { model.setKeepRunningInMenuBar(!model.keepRunningInMenuBar) }
    @objc private func saveDocument() { model.save() }
    @objc private func saveDocumentAs() { model.saveAs() }
    @objc private func clearRecent() { model.clearRecentFiles() }
    @objc private func refreshDestinations() { model.refreshDestinations() }
    @objc private func startSession() { model.start() }
    @objc private func stopSession() { model.stop() }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        revealForPromptAction()
        model.open(url)
    }

    @objc private func chooseChannel(_ sender: NSMenuItem) { model.setChannel(sender.tag) }
    @objc private func chooseVelocity(_ sender: NSMenuItem) { model.setBaseVelocity(sender.tag) }

    @objc private func chooseOutput(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String,
              let selection = OutputSelection(storageValue: value) else { return }
        model.setOutput(selection)
    }

    @objc private func selectPad(_ sender: NSMenuItem) {
        model.select(DrumPad.allCases[sender.tag])
    }

    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: "A four-pad macOS adaptation for the Wii Rock Band drum controller.\n"
                + "Interface textures and the icon are from the original rb2midi 0.48 by Matthew J. Grounds "
                + "(MIT License, http://www.mattgrounds.com/rb2midi/).",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "RB2Midi",
            .credits: credits
        ])
    }

    @objc private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "RB2Midi Help"
        alert.informativeText = """
        Press Start to listen for the Wii RB1 drum controller (USB 1bad:0005). By default MIDI goes to the \
        virtual source \u{201C}RB2MIDI\u{201D}; enable it as a MIDI input in your DAW.

        Click a pad button to edit it (this does not send a note). Note, Volume, and Length edits apply to \
        later hits while running. Output, channel, fixed velocity, and preset changes also apply while running; \
        sounding notes are silenced on the old output or channel first.

        Note names use MIDI 60 = C3. Volume scales the fixed base velocity; the controller does not report \
        hit strength. Knobs and faders: drag, or focus and use the arrow keys; hold Option for fine steps.
        """
        alert.runModal()
    }
}
