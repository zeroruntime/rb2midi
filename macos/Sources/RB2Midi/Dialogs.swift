import AppKit
import RB2MidiAppCore
import UniformTypeIdentifiers

/// Native alerts and file panels.
@MainActor
final class NativeDialogs: AppDialogs {
    weak var window: NSWindow?

    func askToSaveChanges(documentName: String, action: String) -> UnsavedChangesChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Do you want to save the changes made to \u{201C}\(documentName)\u{201D} before \(action)?"
        alert.informativeText = "Your changes will be lost if you don\u{2019}t save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let dontSave = alert.addButton(withTitle: "Don\u{2019}t Save")
        dontSave.keyEquivalent = "d"
        dontSave.keyEquivalentModifierMask = [.command]
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
    }

    func chooseFileToOpen(startingIn directory: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open Preset"
        panel.allowedContentTypes = [.xml]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let directory { panel.directoryURL = directory }
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseSaveLocation(suggestedName: String, startingIn directory: URL?) -> URL? {
        let panel = NSSavePanel()
        panel.title = "Save Preset As"
        panel.allowedContentTypes = [.xml]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        if let directory { panel.directoryURL = directory }
        // NSSavePanel asks for confirmation before replacing an existing file.
        return panel.runModal() == .OK ? panel.url : nil
    }

    func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
