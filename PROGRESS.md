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
| 0 | Baseline check and version control | ⬜ | — | |
| 1 | Extract shared runtime service from the CLI | ⬜ | — | |
| 2 | Lossless preset model and saving | ⬜ | — | |
| 3 | GUI app: status, output, preset chooser, pad editor | ⬜ | — | |
| 4 | Live preset changes and pad test triggers | ⬜ | — | |
| 5 | Menu-bar mode and `.app` packaging | ⬜ | — | |
| 6 | Velocity range and randomization (optional) | ⬜ | — | |
| 7 | DAW end-to-end verification and docs | ⬜ | — | |

### Phase 0: Baseline check and version control
- [ ] `git init` and initial commit of the current state (needs your authorization)
- [ ] Rebuild and rerun the 19 unit tests and the CoreMIDI integration test in this environment
- [ ] Confirm the controller is visible (`hidutil list`)

### Phase 1: Extract shared runtime service
- [ ] Move the HID manager, device selection, MIDI controller and shutdown out of `main.swift` into a library target (e.g. `DrumRuntime`)
- [ ] Keep the CLI as a thin wrapper with identical flags, output and exit codes
- [ ] Keep the invariants: notes silenced before CoreMIDI closes, main-run-loop serialization, delivery-failure semantics
- [ ] Add tests for the service lifecycle; rerun all existing tests and CLI smoke checks

### Phase 2: Lossless preset model and saving
- [ ] Document model that keeps every XML group and field, including `Note2`, pedal, cymbal, curve and random fields
- [ ] Editing touches only the four pads' `Note1` / `NoteLength1` / `NoteVolume1`
- [ ] Round-trip test: load and then save all 10 presets without changes reproduces them (byte-identical, or semantically identical if exact bytes can't be kept)
- [ ] Atomic writes; never overwrite the source without Save / Save As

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

### Phase 6: Velocity features (optional)
- [ ] Decide the fidelity target: the original curve at `0x412370` is unverified
- [ ] Use `VelocityOutputMin/Max` and `VelocityRandom` as a humanize feature on fixed-velocity RB1 hits

### Phase 7: Verification and docs
- [ ] You verify audible playback in Logic Pro and REAPER
- [ ] Update README, HANDOFF and the feature comparison

## Decisions log

| Date | Decision |
|---|---|

## Session log

| Date | Phase | Summary | Verification |
|---|---|---|---|
| 2026-12-14 | — | Read handoff; drafted phases and this tracker | n/a |
