# RB2Midi macOS: progress tracker

Started: 14 December 2026. Context: [HANDOFF.md](HANDOFF.md), [feature comparison](RB2MIDI_FEATURE_COMPARISON.md).

Status key: ⬜ not started · 🟡 in progress · ✅ done · ⏸ deferred · ❌ dropped

Each phase needs explicit approval of its plan before implementation starts.

## Baseline (inherited, already done)

- ✅ Input monitor (raw HID diagnostics), Wii RB1 `1bad:0005`
- ✅ `--midi` mode: XML presets, virtual `RB2MIDI` source, channel/velocity/duration flags
- ✅ 19 unit tests + 1 CoreMIDI integration test passing at handoff

## Phases

| # | Phase | Status | Approved | Notes |
|---|---|---|---|---|
| 0 | Baseline check and version control | ✅ | 2026-12-14 | git `47c5000`; 19/19 unit tests pass; CoreMIDI test flaky (see below) |
| 1+2 | Shared runtime service + lossless preset saving | ✅ | 2026-12-14 | 47 tests pass; hardware verified; commit `e873f1a` |
| 3 | GUI app per `PHASE_3_MAC_APP_PLAN.md` | ✅ | 2026-12-14 | 104 tests pass, reviewed, you tested it with the kit and heard audio; committed |
| 4 | Live routing and preset switching while running | ✅ | 2026-12-14 | 120 tests pass; output and preset switching confirmed by you; committed |
| 5 | Menu-bar mode and `.app` packaging | ⬜ | — | |
| 6 | Velocity range and randomization | ❌ | — | Dropped: not needed |
| 7 | DAW end-to-end verification and docs | ⬜ | — | |

### Phase 0: Baseline check and version control
- [x] `git init` (branch `main`), root `.gitignore`, initial commit `47c5000`
- [x] Rebuild and rerun the 19 unit tests: **19/19 pass**
- [x] CoreMIDI integration test: **passed 2 of 7 runs; the others hit the 5 s timeout**. Cause: the test sends immediately after `MIDIPortConnectSource`, before CoreMIDI finishes connecting (asynchronous), so the notes are dropped. This is an older issue in the test, not the product send path. The fix goes into Phase 1+2.
- [x] Controller visible in `hidutil list` (`0x1bad:0x5`, Harmonix Drum Controller for Nintendo Wii)

### Phase 1+2a: Extract shared runtime service
- [x] `DrumRuntime` library: `MIDIEngine`, `DrumHIDInput`, `FirstDeviceSelection`, `DrumSession` (single ordered `stop()`); `MIDIOutputPort` protocol in DrumCore
- [x] CLI is a thin wrapper (521 → 298 lines); same flags, output and exit codes; 6 smoke checks pass
- [x] Note-off polling: 5 ms `Timer` in `.common` run-loop modes (works in CLI and future app)
- [x] 14 new runtime tests (shutdown order, failure handling, retrigger, timer, first-device selection)
- [x] Live check without hits: diagnostic and MIDI modes open the controller and exit 0
- [x] Code review: no blocking issues. Parity items checked against `47c5000` and unchanged. Fixed: rounded no-op comparison, `-0.0`; added 3 edge-case tests
- [x] Hardware check by you: all 4 pads with correct notes and durations, quick red retrigger, red+green together, no errors

### Phase 1+2b: Lossless preset model and saving
- [x] `PresetDocument`: byte-level patching of the four pads' `Note1`/`NoteLength1`/`NoteVolume1`; everything else untouched
- [x] All 10 presets round-trip **byte-identical**; edits change exactly the targeted lines; each save is reparsed and checked
- [x] Atomic writes; `newFromDefaults()` template is an exact copy of `defaults.xml`
- [x] CoreMIDI integration test fixed (wait for connection; compare byte stream). Now 5/5 passing

### Phase 3: GUI app (SwiftUI). Spec: [PHASE_3_MAC_APP_PLAN.md](PHASE_3_MAC_APP_PLAN.md)
- [x] Runtime: `NoteScheduler.silence(note:)`, `updatePreset(_:)` live pad edits, `DrumHIDEvent.padsHit`; HID input now scheduled in common run-loop modes (hits keep flowing while menus/dialogs are open)
- [x] `RB2MidiAppCore`: `AppModel` (document, routing, session lifecycle, Save/Discard/Cancel, restore, recent files), note naming (60 = C3), length conversion, preferences, injectable services
- [x] `RB2Midi`: AppKit window and menus (File/Channel/Input/Output/Help) hosting custom SwiftUI: header, fixed-velocity panel, note button and piano picker, rotary knobs, four strips with faders and hit lights, session bar and routing popover
- [x] Tests: 104 total (49 app-core); CoreMIDI test passed 3/3; release build OK; CLI smoke checks pass; no compiler warnings
- [x] Review: no blocking issues. Fixed: reopening the same file after Save showed stale contents (regression test added); restore banner buttons now disabled while running
- [x] Visual: screenshots in `docs/screenshots/phase3-*.png` (rendered in-process, because Screen Recording permission is denied for this session)
- [x] App launches; controller detected ("Controller connected") in a real Start
- [x] **You tested it with the kit**: all four pads flash and play audibly in your DAW. Blue was silent at first because `myset4b worship with claves.xml` maps it to note 19 (the legacy Kick note), which the instrument has no sound for. Changing it in the app to 36 (C1) made it play. This also confirms that live note edits work.
- [x] You confirmed: a zero-volume pad still flashes; disabling or reassigning a sounding pad works; the title bar, menus and quit prompt work; Save As works
- [x] Save As result: `test.xml` is byte-identical to `defaults.xml` (no-edit save is lossless), and `drum-monitor` loads it with the expected four pads
- [ ] Not explicitly confirmed: a *disabled* pad (note = -1) flashing. Covered by an app-core test and uses the same activity path as the zero-volume case
- Note: `test.xml` in the repo root makes the preset tests see 11 files, but they expect 10
- [x] Commit authorized by you

Known Phase 3 limitations:
- Voices are tracked per pitch: if two pads share a note, reassigning one cuts the other's sounding note
- Not captured visually here: title-bar edited state, menus, popovers and native dialogs
- Tab-focusing knobs and faders may need macOS Keyboard Navigation enabled; click focus and arrow keys work
- A test launch left `~/Library/Preferences/RB2Midi.plist` holding only the window position

### Phase 4: Live routing and preset switching
- [x] Runtime: `MIDIEngine/DrumSession.reconfigure(output:channel:baseVelocity:)`. Silences sounding notes on the old output and channel, switches, then closes the old output; a velocity-only change sends nothing; failures are handled safely. 6 new tests
- [x] App: routing lock removed; the new output is opened before switching (on failure the old one keeps working and an error is shown); settings are saved only on success; New, Open, Open Recent and Try Again work while running via `updatePreset`; UI unlocked
- [x] Preset corpus tests use a fixed list of the 10 original presets (the suite passes with your `test.xml` present)
- [x] Checks: 120 tests pass, no warnings; CoreMIDI 3/3; release build; CLI smoke checks
- [x] Review: nothing blocking. Fixed two stale "requires Stop" texts; pinned in a test that a failed switch still keeps your chosen output for the next Start
- [x] Your hardware check: output switching and preset switching while playing work. A live channel change was not confirmed on hardware (you judged it low priority); it's covered by unit tests
- [x] Commit authorized by you
- ~~On-screen test-hit buttons~~ (dropped)

### Phase 5: Menu bar and packaging
- [ ] Menu-bar extra (status, preset switcher, show window, quit)
- [ ] Build a `.app` bundle with a script: Info.plist, icon, ad-hoc signing
- [ ] Document the first-run Input Monitoring permission (needed for HID)

### Phase 6: Velocity features: dropped


### Phase 7: Verification and docs
- [ ] You verify audible playback in Logic Pro and REAPER
- [ ] Update README, HANDOFF and the feature comparison

### Known limitations carried forward (from review, unchanged from original behavior)
- After an output failure, hits arriving before the loop exits still send a note-on (then cleanup silences them)
- A note-off whose send fails is not retried
- With two controllers, unplugging the selected one doesn't promote the other until it is replugged
- Preset test asserts exactly 10 root XML files: adjust if presets are added

## Decisions log

| Date | Decision |
|---|---|
| 2026-12-14 | Start version control (git, branch `main`) |
| 2026-12-14 | GUI uses native SwiftUI; `original_images/` is a layout reference only |
| 2026-12-14 | Phase 6 (velocity curves and randomization) dropped |
| 2026-12-14 | Phases 1 and 2 combined into one plan |
| 2026-12-14 | Phase 1+2 plan approved; commit to `main` authorized at phase end (no push) |
| 2026-12-14 | `.vscode/` ignored (editor-generated) |
| 2026-12-14 | Phase 3 follows the user's `PHASE_3_MAC_APP_PLAN.md`: live pad edits moved from Phase 4 into Phase 3; app restores into Stopped; original-style visuals are acceptance criteria |
| 2026-12-14 | Phase 3 commit authorized by you after your app test |
| 2026-12-14 | Silent Blue pad explained: preset note 19 has no sound in the instrument; remapped to 36 in the app (not saved to `myset4b worship with claves.xml`, which is unchanged) |
| 2026-12-14 | You completed the Phase 3 hardware/UI checks |
| 2026-12-14 | Phase 4: on-screen test-hit buttons dropped |
| 2026-12-14 | Phase 4 accepted and committed; live channel change on hardware left unverified (low priority) |

## Session log

| Date | Phase | Summary | Verification |
|---|---|---|---|
| 2026-12-14 | — | Read handoff; drafted phases and this tracker | n/a |
| 2026-12-14 | 0 | git init + initial commit; baseline tests | 19/19 unit pass; CoreMIDI test 2/7 pass (flaky test) |
| 2026-12-14 | 1+2 | `DrumRuntime` extraction; `PresetDocument`; CoreMIDI test fix | 47 tests (1 gated skip) pass; CoreMIDI 5/5; 6 CLI smoke checks; live pad check |
| 2026-12-14 | 3 | Runtime live-edit APIs (direct), app (complex-implementer), review (code-reviewer), validation (code-validator), review fixes (direct) | 104 tests pass; CoreMIDI 3/3; release build; CLI smoke; launch check; your checks passed |
| 2026-12-14 | 4 | Runtime `reconfigure` (direct), app unlock + live switching (implementer), review (code-reviewer), fixes (direct) | 120 tests pass; CoreMIDI 3/3; release build; CLI smoke; your check passed (channel change not verified on hardware) |
