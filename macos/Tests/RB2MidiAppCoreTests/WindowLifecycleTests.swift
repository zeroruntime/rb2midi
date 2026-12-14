@testable import RB2MidiAppCore
import XCTest

@MainActor
final class WindowLifecycleTests: AppModelTestCase {
    func testKeepRunningPreferenceDefaultsToTrueAndPersists() {
        XCTAssertTrue(preferences.keepRunningInMenuBar)
        preferences.keepRunningInMenuBar = false
        XCTAssertFalse(preferences.keepRunningInMenuBar)
        XCTAssertFalse(AppPreferences(defaults: defaults).keepRunningInMenuBar)
        preferences.keepRunningInMenuBar = true
        XCTAssertTrue(AppPreferences(defaults: defaults).keepRunningInMenuBar)
    }

    func testModelTogglePersistsPreference() throws {
        let model = makeModel()
        XCTAssertTrue(model.keepRunningInMenuBar)
        model.setKeepRunningInMenuBar(false)
        XCTAssertFalse(model.keepRunningInMenuBar)
        XCTAssertFalse(preferences.keepRunningInMenuBar)
    }

    func testCloseVersusQuitDecisions() {
        XCTAssertEqual(WindowLifecycle.closeAction(keepRunningInMenuBar: true), .hideWindow)
        XCTAssertEqual(WindowLifecycle.closeAction(keepRunningInMenuBar: false), .promptAndQuit)
        XCTAssertFalse(WindowLifecycle.terminatesAfterLastWindowClosed(keepRunningInMenuBar: true))
        XCTAssertTrue(WindowLifecycle.terminatesAfterLastWindowClosed(keepRunningInMenuBar: false))
    }

    func testHiddenWindowWithUnsavedEditsIsShownForQuitPrompt() {
        XCTAssertTrue(WindowLifecycle.needsWindowForQuitPrompt(windowVisible: false, hasUnsavedChanges: true))
        XCTAssertFalse(WindowLifecycle.needsWindowForQuitPrompt(windowVisible: false, hasUnsavedChanges: false))
        XCTAssertFalse(WindowLifecycle.needsWindowForQuitPrompt(windowVisible: true, hasUnsavedChanges: true))
    }

    func testAccessDeniedMessageNamesTheHostApp() {
        let bundled = SessionState.accessDenied.detail(bundledApp: true)
        XCTAssertTrue(bundled.contains("Allow Input Monitoring for RB2Midi in System Settings"))
        XCTAssertFalse(bundled.contains("Terminal"))
        let terminal = SessionState.accessDenied.detail(bundledApp: false)
        XCTAssertTrue(terminal.contains("the app that launched RB2Midi (for example Terminal)"))
        XCTAssertEqual(SessionState.listening.detail(bundledApp: true), SessionState.listening.detail(bundledApp: false))
    }
}
