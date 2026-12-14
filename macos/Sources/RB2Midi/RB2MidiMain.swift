import AppKit
import Combine
import RB2MidiAppCore
import SwiftUI

/// Entry point. The window and menu bar are AppKit so window closing,
/// termination, edited state, and dynamic menus behave natively on macOS 12+;
/// all window content is SwiftUI.
@main
enum RB2MidiMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let dialogs = NativeDialogs()
    private lazy var model = AppModel(services: AppModel.Services(
        sessionFactory: LiveSessionFactory(),
        preferences: AppPreferences(defaults: Self.preferencesDomain),
        dialogs: dialogs))
    private var menus: MainMenuController?
    private var statusItem: StatusItemController?

    private static var preferencesDomain: UserDefaults {
        #if DEBUG
        DevSnapshot.defaultsSuite
        #else
        .standard
        #endif
    }
    private var window: NSWindow?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = Theme.bundledImage("aboutimage") { NSApp.applicationIconImage = icon }

        let menus = MainMenuController(model: model,
                                       openAction: { [weak self] in self?.model.openDocument() },
                                       showWindow: { [weak self] in self?.showWindow() },
                                       revealForPrompt: { [weak self] in self?.revealWindowForPromptIfNeeded() })
        NSApp.mainMenu = menus.buildMainMenu()
        self.menus = menus
        let statusItem = StatusItemController(menu: menus.statusMenu)
        self.statusItem = statusItem
        model.$sessionState
            .receive(on: DispatchQueue.main)
            .sink { state in statusItem.update(state: state) }
            .store(in: &subscriptions)
        model.activity.$hitCounts
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { _ in statusItem.flash() }
            .store(in: &subscriptions)

        let root = ContentView(openAction: { [weak self] in self?.model.openDocument() })
            .environmentObject(model)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: ContentView.size),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.contentView = NSHostingView(rootView: root)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("RB2MidiMainWindow")
        if !window.setFrameUsingName("RB2MidiMainWindow") { window.center() }
        dialogs.window = window
        self.window = window

        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.syncWindow() }
            }
            .store(in: &subscriptions)
        syncWindow()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Start without a focused knob; Tab or a click focuses controls.
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
        #if DEBUG
        DevSnapshot.runIfRequested(window: window, model: model)
        #endif
    }

    private func syncWindow() {
        guard let window else { return }
        let size = ContentView.size(for: model)
        if window.contentLayoutRect.size != size {
            // Grow or shrink downward, keeping the title bar in place.
            var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
            frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
            window.setFrame(frame, display: true, animate: false)
        }
        window.title = model.windowTitle
        window.isDocumentEdited = model.isDirty
        window.representedURL = model.documentURL
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        WindowLifecycle.terminatesAfterLastWindowClosed(keepRunningInMenuBar: model.keepRunningInMenuBar)
    }

    /// Save/Discard/Cancel, then the ordered session stop, before quitting.
    /// A hidden window with unsaved edits is shown first so the prompt has context.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        revealWindowForPromptIfNeeded()
        return model.prepareToQuit() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop() // Already stopped by prepareToQuit; idempotent safety net.
    }

    /// Dock or Finder reopen while the window is hidden brings it back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    /// Closing hides the window (session keeps running) or quits, per the preference.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch WindowLifecycle.closeAction(keepRunningInMenuBar: model.keepRunningInMenuBar) {
        case .hideWindow:
            hideWindow()
            return false
        case .promptAndQuit:
            return model.prepareToQuit()
        }
    }

    private var windowIsVisible: Bool { window?.isVisible == true && NSApp.activationPolicy() == .regular }

    private func hideWindow() {
        window?.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
    }

    func showWindow() {
        guard let window else { return }
        NSApp.setActivationPolicy(.regular)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func revealWindowForPromptIfNeeded() {
        if WindowLifecycle.needsWindowForQuitPrompt(windowVisible: windowIsVisible, hasUnsavedChanges: model.isDirty) {
            showWindow()
        }
    }
}
