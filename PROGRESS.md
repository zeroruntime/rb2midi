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
| 1+2 | Shared runtime service + lossless preset saving | ✅ | 2026-12-14 | 47 tests pass; hardware verified; committed |
| 3 | GUI app: status, output, preset chooser, pad editor | ⬜ | — | Native SwiftUI, layout inspired by `original_images/` |
| 4 | Live preset changes and pad test triggers | ⬜ | — | |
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

### Phase 3: GUI app (SwiftUI)
- [ ] Controller connection status and a live pad-activity indicator
- [ ] MIDI output picker (virtual `RB2MIDI` or an existing destination), plus channel and base velocity
- [ ] Preset chooser (open, recent, folder list), Save and Save As
- [ ] Four-pad editor: note (with name, e.g. D#4), enabled, note length (seconds shown), volume
- [ ] Unsaved-changes prompt; quitting flushes notes

### Phase 4: Live changes and test triggers
- [ ] Apply edits and preset switches while running, with a defined note-flush policy
- [ ] Flush active notes when the output or channel changes
- [ ] On-screen "test hit" button per pad (works without the kit)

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

## Session log

| Date | Phase | Summary | Verification |
|---|---|---|---|
| 2026-12-14 | — | Read handoff; drafted phases and this tracker | n/a |
| 2026-12-14 | 0 | git init + initial commit; baseline tests | 19/19 unit pass; CoreMIDI test 2/7 pass (flaky test) |
| 2026-12-14 | 1+2 | `DrumRuntime` extraction; `PresetDocument`; CoreMIDI test fix | 47 tests (1 gated skip) pass; CoreMIDI 5/5; 6 CLI smoke checks; live pad check |
