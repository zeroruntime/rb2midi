@testable import DrumCore
import DrumRuntime
import IOKit
@testable import RB2MidiAppCore
import XCTest

@MainActor
final class AppModelSessionTests: AppModelTestCase {
    /// Opens the test preset (red=38 for 1.0 s, yellow disabled, blue=40,
    /// green=42 silent) and starts a session.
    private func runningModel() throws -> (AppModel, FakeSession) {
        let model = makeModel()
        XCTAssertTrue(model.open(try writeTestPreset()))
        model.start()
        let session = try XCTUnwrap(factory.session)
        XCTAssertTrue(model.isRunning)
        return (model, session)
    }

    // MARK: Lifecycle and status

    func testStartUsesRoutingAndStatusFollowsController() throws {
        let model = makeModel()
        model.setChannel(4)
        model.setBaseVelocity(90)
        model.start()
        XCTAssertEqual(factory.configurations,
                       [SessionConfiguration(output: .virtualSource, channel: 4, baseVelocity: 90)])
        let session = try XCTUnwrap(factory.session)
        XCTAssertEqual(session.startCount, 1)
        XCTAssertEqual(model.sessionState, .listening)

        session.connect()
        XCTAssertEqual(model.sessionState, .controllerConnected)
        session.disconnect()
        XCTAssertEqual(model.sessionState, .controllerDisconnected)
        XCTAssertTrue(model.isRunning, "listening continues after a disconnect")
        session.connect()
        XCTAssertEqual(model.sessionState, .controllerConnected)

        model.start()
        XCTAssertEqual(factory.sessions.count, 1, "Start while running does nothing")
    }

    func testStopIsOrderedAndSessionsAreSingleUse() throws {
        let (model, session) = try runningModel()
        session.hit([.red, .blue], at: 0)
        model.stop()
        XCTAssertEqual(model.sessionState, .stopped)
        XCTAssertFalse(model.isRunning)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(session.output.log, [
            .sent(on(38, 100)), .sent(on(40, 100)),
            .sent(off(38)), .sent(off(40)),
            .closed
        ], "notes are silenced before the output closes")
        XCTAssertTrue(session.engine.activeNoteNumbers.isEmpty)

        // Late events from the stopped session are ignored.
        session.connect()
        XCTAssertEqual(model.sessionState, .stopped)

        model.start()
        XCTAssertEqual(factory.sessions.count, 2, "Start creates a fresh session")
        XCTAssertFalse(factory.sessions[1] === session)
    }

    func testAccessDeniedAndOtherInputErrorsStopTheSession() throws {
        factory.startStatus = kIOReturnNotPermitted
        let model = makeModel()
        model.start()
        XCTAssertEqual(model.sessionState, .accessDenied)
        XCTAssertFalse(model.isRunning)
        XCTAssertEqual(factory.session?.stopCount, 1, "a failed start still releases resources")
        XCTAssertTrue(model.sessionState.detail.contains("Input Monitoring"))

        factory.startStatus = kIOReturnNoDevice
        model.start()
        XCTAssertEqual(model.sessionState, .inputError(kIOReturnNoDevice))
        XCTAssertEqual(factory.sessions.last?.stopCount, 1)

        model.dismissSessionError()
        XCTAssertEqual(model.sessionState, .stopped)
    }

    func testOutputCreationFailureShowsError() {
        factory.makeError = FakeFactoryError()
        let model = makeModel()
        model.start()
        XCTAssertFalse(model.isRunning)
        guard case .outputError(let message) = model.sessionState else { return XCTFail("\(model.sessionState)") }
        XCTAssertTrue(message.contains("fake output could not be created"))
    }

    func testUnavailableDestinationIsShownNotSubstituted() {
        preferences.output = .destination("Gone")
        factory.destinations = ["Other"]
        let model = makeModel()
        XCTAssertEqual(model.output, .destination("Gone"))
        XCTAssertFalse(model.outputIsAvailable)
        XCTAssertEqual(model.outputLabel, "Gone (unavailable)")

        model.start()
        XCTAssertFalse(model.isRunning)
        XCTAssertTrue(factory.configurations.isEmpty, "no output is opened in its place")
        XCTAssertEqual(model.output, .destination("Gone"))
        guard case .outputError(let message) = model.sessionState else { return XCTFail("\(model.sessionState)") }
        XCTAssertTrue(message.contains("Gone"))

        factory.destinations = ["Other", "Gone"]
        model.refreshDestinations()
        XCTAssertTrue(model.outputIsAvailable)
        model.start()
        XCTAssertEqual(factory.configurations.last?.output, .destination("Gone"))
        XCTAssertTrue(model.isRunning)
    }

    // MARK: Live routing and preset switching while running

    func testPadEditsAndSaveStayLiveWhileRunning() throws {
        let (model, session) = try runningModel()
        model.setVolume(0.5, for: .red)
        XCTAssertEqual(session.presetUpdates.count, 1)
        XCTAssertEqual(session.engine.preset, model.preset)
        model.setVolume(0.5, for: .red) // unchanged: no redundant update
        XCTAssertEqual(session.presetUpdates.count, 1)
        XCTAssertTrue(model.save(), "saving is allowed while running")
        model.stop()
        model.setChannel(5)
        XCTAssertEqual(model.channel, 5)
        XCTAssertEqual(session.reconfigureCount, 0)
    }

    func testVelocityChangeAppliesToNextHitWithoutSends() throws {
        let (model, session) = try runningModel()
        model.setBaseVelocity(30)
        XCTAssertEqual(model.baseVelocity, 30)
        XCTAssertEqual(preferences.baseVelocity, 30)
        XCTAssertTrue(session.output.sent.isEmpty)
        XCTAssertTrue(factory.madeOutputs.isEmpty)
        session.hit([.red], at: 0)
        XCTAssertEqual(session.output.sent, [on(38, 30)])
    }

    func testChannelChangeSilencesOldChannelThenUsesNew() throws {
        let (model, session) = try runningModel()
        session.hit([.red], at: 0)
        model.setChannel(5)
        XCTAssertEqual(model.channel, 5)
        XCTAssertEqual(preferences.channel, 5)
        XCTAssertEqual(session.output.sent, [on(38, 100), off(38, channel: 10)])
        session.hit([.blue], at: 0.1)
        XCTAssertEqual(session.output.sent.last, on(40, 100, channel: 5))
        XCTAssertTrue(model.isRunning)
        XCTAssertFalse(session.output.log.contains(.closed))
    }

    func testOutputSwitchUsesNewOutputAndClosesOldAfterOffs() throws {
        let (model, session) = try runningModel()
        session.hit([.red], at: 0)
        model.setOutput(.destination("Synth"))
        XCTAssertEqual(model.output, .destination("Synth"))
        XCTAssertEqual(preferences.output, .destination("Synth"))
        XCTAssertEqual(session.output.log, [.sent(on(38, 100)), .sent(off(38)), .closed])
        let made = try XCTUnwrap(factory.madeOutputs.last)
        XCTAssertEqual(made.selection, .destination("Synth"))
        XCTAssertTrue(made.output.log.isEmpty)
        session.hit([.blue], at: 0.1)
        XCTAssertEqual(made.output.sent, [on(40, 100)])
        XCTAssertFalse(made.output.log.contains(.closed))
        XCTAssertTrue(model.isRunning)
    }

    func testOutputCreationFailureKeepsEverything() throws {
        let (model, session) = try runningModel()
        factory.makeOutputError = FakeFactoryError()
        model.setOutput(.destination("Gone"))
        XCTAssertEqual(model.output, .virtualSource)
        XCTAssertEqual(preferences.output, .virtualSource)
        XCTAssertTrue(model.isRunning)
        XCTAssertEqual(session.reconfigureCount, 0)
        XCTAssertTrue(session.output.log.isEmpty)
        XCTAssertEqual(dialogs.errors.count, 1)
        XCTAssertTrue(dialogs.errors[0].contains("fake output could not be created"))
    }

    func testSameValueChangesAreNoOps() throws {
        let (model, session) = try runningModel()
        model.setOutput(.virtualSource)
        model.setChannel(model.channel)
        model.setBaseVelocity(model.baseVelocity)
        model.setChannel(99) // invalid
        XCTAssertEqual(session.reconfigureCount, 0)
        XCTAssertTrue(factory.madeOutputs.isEmpty)
        XCTAssertTrue(session.output.log.isEmpty)
        XCTAssertTrue(dialogs.errors.isEmpty)
    }

    func testPreferencesPersistedOnlyOnSuccess() throws {
        preferences.channel = 10
        let (model, _) = try runningModel()
        factory.makeOutputError = FakeFactoryError()
        model.setOutput(.destination("X"))
        XCTAssertEqual(preferences.output, .virtualSource)
        factory.makeOutputError = nil
        model.setOutput(.destination("X"))
        XCTAssertEqual(preferences.output, .destination("X"))
    }

    func testSilenceFailureDuringOutputSwitchEntersErrorWithOrderedStop() throws {
        let (model, session) = try runningModel()
        session.hit([.red], at: 0)
        session.output.failSends = true
        model.setOutput(.destination("Synth"))
        XCTAssertFalse(model.isRunning)
        guard case .outputError = model.sessionState else { return XCTFail("\(model.sessionState)") }
        let made = try XCTUnwrap(factory.madeOutputs.last)
        XCTAssertEqual(made.output.log, [.closed], "engine closed the unused new output")
        XCTAssertEqual(session.stopCount, 0, "stop is deferred")
        runDeferred()
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(session.output.log.last, .closed)
        // Deliberate: the session stops anyway, so the user's choice is kept for the next Start.
        XCTAssertEqual(model.output, .destination("Synth"))
        XCTAssertEqual(preferences.output, .destination("Synth"))
    }

    func testOpenNewAndOpenRecentWhileRunningUpdateLivePreset() throws {
        let (model, session) = try runningModel()
        let other = try copyOfRepoPreset("myset.xml")
        dialogs.openURL = other
        XCTAssertTrue(model.openDocument())
        XCTAssertEqual(session.presetUpdates.count, 1)
        XCTAssertEqual(session.presetUpdates.last, model.preset)
        XCTAssertEqual(model.documentURL, other)

        XCTAssertTrue(model.open(other))
        XCTAssertEqual(session.presetUpdates.count, 2)

        XCTAssertTrue(model.newDocument())
        XCTAssertEqual(session.presetUpdates.count, 3)
        XCTAssertEqual(session.presetUpdates.last, model.preset)
        XCTAssertNil(model.documentURL)
        XCTAssertEqual(session.engine.preset, model.preset)
        XCTAssertTrue(model.isRunning)
        XCTAssertEqual(session.stopCount, 0)
    }

    func testUnsavedPromptStillShownAndCancelKeepsSessionAndDocument() throws {
        let (model, session) = try runningModel()
        model.setVolume(0.5, for: .red)
        let updatesBefore = session.presetUpdates.count
        let before = model.document
        dialogs.openURL = try copyOfRepoPreset("myset.xml")
        dialogs.unsavedAnswers = [.cancel, .cancel]
        XCTAssertFalse(model.openDocument())
        XCTAssertFalse(model.newDocument())
        XCTAssertEqual(dialogs.unsavedPrompts.count, 2)
        XCTAssertEqual(model.document, before)
        XCTAssertEqual(session.presetUpdates.count, updatesBefore)
        XCTAssertTrue(model.isRunning)

        dialogs.unsavedAnswers = [.discard]
        XCTAssertTrue(model.newDocument())
        XCTAssertEqual(session.presetUpdates.count, updatesBefore + 1)
    }

    func testRetryRestoreWhileRunningUpdatesLivePreset() throws {
        let url = tempDirectory.appendingPathComponent("later.xml")
        preferences.lastPresetPath = url.path
        let model = makeModel()
        XCTAssertNotNil(model.restoreIssue)
        model.start()
        let session = try XCTUnwrap(factory.session)
        try FileManager.default.copyItem(at: Self.repoRoot.appendingPathComponent("myset2.xml"), to: url)
        XCTAssertTrue(model.retryRestore())
        XCTAssertEqual(session.presetUpdates.last, model.preset)
        XCTAssertNil(model.restoreIssue)
    }

    // MARK: Live edits through the real engine

    func testVolumeAndLengthAffectLaterHitsAndKeepSoundingDeadlines() throws {
        let (model, session) = try runningModel()
        session.hit([.red], at: 0) // 38 for 1.000 s at velocity 100
        model.setVolume(0.5, for: .red)
        model.setLength(normalized: 0.2, for: .red) // 0.135 s
        XCTAssertEqual(session.output.sent, [on(38, 100)], "volume/length edits send nothing")

        session.poll(at: 0.5)
        XCTAssertEqual(session.output.sent, [on(38, 100)], "old deadline retained")
        session.poll(at: 1.0)
        XCTAssertEqual(session.output.sent, [on(38, 100), off(38)])

        session.hit([.red], at: 2.0)
        XCTAssertEqual(session.output.sent.last, on(38, 50))
        session.poll(at: 2.134)
        XCTAssertEqual(session.output.sent.last, on(38, 50))
        session.poll(at: 2.135)
        XCTAssertEqual(session.output.sent.last, off(38))
        XCTAssertTrue(session.engine.activeNoteNumbers.isEmpty)
    }

    func testNoteReassignmentAndDisableSilenceTheOldPitch() throws {
        let (model, session) = try runningModel()
        session.hit([.red, .blue], at: 0)
        model.setNote(50, for: .red)
        XCTAssertEqual(session.output.sent, [on(38, 100), on(40, 100), off(38)])
        XCTAssertEqual(session.engine.activeNoteNumbers, [40], "other pending offs continue")

        session.hit([.red], at: 0.1)
        XCTAssertEqual(session.output.sent.last, on(50, 100))
        model.setNote(nil, for: .red)
        XCTAssertEqual(session.output.sent.last, off(50))

        let sentBefore = session.output.sent.count
        session.hit([.red], at: 0.2)
        XCTAssertEqual(session.output.sent.count, sentBefore, "disabled pad sends no MIDI")
        XCTAssertEqual(model.activity.count(for: .red), 3, "but every physical hit still flashes")

        session.poll(at: 1.0)
        XCTAssertEqual(session.output.sent.last, off(40))
        XCTAssertTrue(session.engine.activeNoteNumbers.isEmpty, "no stuck notes")
    }

    func testSharedPitchIsSilencedTogether() throws {
        let (model, session) = try runningModel()
        model.setNote(38, for: .blue) // blue now shares red's pitch
        session.hit([.red], at: 0)
        XCTAssertEqual(session.engine.activeNoteNumbers, [38])
        // Reassigning blue away from 38 silences pitch 38, which is also red's voice:
        // the engine tracks voices per MIDI pitch, not per pad.
        model.setNote(41, for: .blue)
        XCTAssertEqual(session.output.sent.last, off(38))
        XCTAssertTrue(session.engine.activeNoteNumbers.isEmpty)
        session.poll(at: 2)
        XCTAssertEqual(session.output.sent.filter { $0 == off(38) }.count, 1, "no duplicate note-off later")
    }

    func testHitsFlashForDisabledSilentAndSimultaneousPads() throws {
        let (model, session) = try runningModel()
        session.hit([.red, .green], at: 0) // green has zero volume
        session.hit([.yellow], at: 0.1) // yellow is disabled
        session.hit([.red], at: 0.2)
        XCTAssertEqual(model.activity.hitCounts, [.red: 2, .green: 1, .yellow: 1])
        XCTAssertEqual(session.output.sent.filter { $0.kind == .noteOn }.map(\.note), [38, 38])
    }

    func testTransportFailureStopsSafelyAndKeepsEdits() throws {
        let (model, session) = try runningModel()
        model.setNote(45, for: .blue)
        session.hit([.red], at: 0)
        session.output.failSends = true
        session.hit([.blue], at: 0.1)

        XCTAssertFalse(model.isRunning, "no misleading running state")
        guard case .outputError = model.sessionState else { return XCTFail("\(model.sessionState)") }
        XCTAssertEqual(session.stopCount, 0, "stop runs after the failing callback returns")
        XCTAssertEqual(deferred.count, 1)
        runDeferred()
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(session.output.log.last, .closed)
        XCTAssertTrue(session.engine.activeNoteNumbers.isEmpty)

        XCTAssertTrue(model.isDirty, "edited document retained")
        XCTAssertEqual(model.note(for: .blue), 45)

        model.start()
        XCTAssertEqual(factory.sessions.count, 2)
        XCTAssertTrue(model.isRunning)
        XCTAssertEqual(model.sessionState, .listening)
    }

    func testStartFlushesAPendingFailedSessionFirst() throws {
        let (model, session) = try runningModel()
        session.output.failSends = true
        session.hit([.red], at: 0)
        XCTAssertEqual(session.stopCount, 0)
        model.start()
        XCTAssertEqual(session.stopCount, 1, "old session fully stopped before a new one opens")
        runDeferred()
        XCTAssertEqual(session.stopCount, 2, "deferred stop is idempotent")
        XCTAssertTrue(model.isRunning)
    }

    // MARK: Quit

    func testAcceptedQuitSilencesBeforeClosingOutput() throws {
        let (model, session) = try runningModel()
        model.setVolume(0.5, for: .blue)
        session.hit([.red], at: 0)
        dialogs.unsavedAnswers = [.discard]
        XCTAssertTrue(model.prepareToQuit())
        XCTAssertTrue(model.closeApproved)
        XCTAssertFalse(model.isRunning)
        XCTAssertEqual(session.output.log.suffix(2), [.sent(off(38)), .closed])
        XCTAssertTrue(model.prepareToQuit(), "a second request (window close then quit) does not prompt again")
        XCTAssertEqual(dialogs.unsavedPrompts.count, 1)
        model.start()
        XCTAssertEqual(factory.sessions.count, 1, "no new session after quitting was accepted")
    }

    func testCancelledQuitKeepsSessionAndEdits() throws {
        let (model, session) = try runningModel()
        model.setVolume(0.5, for: .blue)
        dialogs.unsavedAnswers = [.cancel]
        XCTAssertFalse(model.prepareToQuit())
        XCTAssertFalse(model.closeApproved)
        XCTAssertTrue(model.isRunning)
        XCTAssertEqual(session.stopCount, 0)
        XCTAssertTrue(model.isDirty)
        XCTAssertEqual(model.volume(for: .blue), 0.5)

        model.setVolume(0.25, for: .blue)
        XCTAssertEqual(session.engine.preset[.blue].noteVolume, 0.25, "still live after cancel")
    }

    func testQuitWithFailedSaveIsCancelled() throws {
        let (model, session) = try runningModel()
        model.setVolume(0.5, for: .blue)
        try FileManager.default.removeItem(at: tempDirectory) // the document's folder disappears
        dialogs.unsavedAnswers = [.save]
        XCTAssertFalse(model.prepareToQuit())
        XCTAssertTrue(model.isRunning)
        XCTAssertEqual(session.stopCount, 0)
        XCTAssertTrue(model.isDirty)
        XCTAssertEqual(dialogs.errors.count, 1)
    }

    func testCleanQuitDoesNotPrompt() throws {
        let (model, session) = try runningModel()
        XCTAssertTrue(model.prepareToQuit())
        XCTAssertTrue(dialogs.unsavedPrompts.isEmpty)
        XCTAssertEqual(session.stopCount, 1)
    }
}
