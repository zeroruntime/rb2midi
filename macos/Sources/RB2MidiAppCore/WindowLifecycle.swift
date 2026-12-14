import Foundation

/// What closing the main window should do.
public enum WindowCloseAction: Equatable, Sendable {
    /// Hide the window; the session keeps running and no prompt is shown.
    case hideWindow
    /// Resolve unsaved changes and quit (the pre-menu-bar behavior).
    case promptAndQuit
}

/// Pure decisions for window close and quit, kept testable outside AppKit.
public enum WindowLifecycle {
    public static func closeAction(keepRunningInMenuBar: Bool) -> WindowCloseAction {
        keepRunningInMenuBar ? .hideWindow : .promptAndQuit
    }

    /// With the menu-bar preference on, the app must outlive its last window.
    public static func terminatesAfterLastWindowClosed(keepRunningInMenuBar: Bool) -> Bool {
        !keepRunningInMenuBar
    }

    /// A hidden window with unsaved edits must be shown before the quit prompt
    /// so the user can see what the Save/Discard/Cancel dialog refers to.
    public static func needsWindowForQuitPrompt(windowVisible: Bool, hasUnsavedChanges: Bool) -> Bool {
        !windowVisible && hasUnsavedChanges
    }
}
