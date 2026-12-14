# RB2Midi for macOS

A native macOS version of [RB2Midi](https://www.mattgrounds.com/rb2midi/): it
turns hits on a Harmonix Nintendo Wii Rock Band 1 drum kit (USB `1bad:0005`)
into MIDI notes for Logic Pro, REAPER or any other MIDI software. It includes
a Mac app (`RB2Midi`) and a command-line tool (`drum-monitor`). The original
Windows program and its MIT license are by its original author; see
[license.txt](license.txt).

- **Install the ready-made app:** see [docs/INSTALL.md](docs/INSTALL.md).
- **Project history and status:** see [PROGRESS.md](PROGRESS.md).

## What's not included

This is an unofficial, partial rebuild for one setup, not a complete remake
of RB2Midi:

- **One controller:** only the Wii Rock Band 1 drum kit (USB `1bad:0005`). Other
  Rock Band drum models are not supported.
- **Four pads only:** red, yellow, blue and green. No kick pedal, hi-hat pedal
  or cymbal controls.
- **Fixed velocity:** a base velocity scaled by each pad's volume. No velocity
  curves, no randomization and no hit-strength sensitivity (RB1 pads don't
  report hit strength).
- **Adapted interface:** inspired by the original's look, not a faithful copy.

Original presets still open, and saving keeps every setting the app doesn't
use (pedal, cymbal, velocity curve, and so on) exactly as it was.

## Command-line tool

`drum-monitor` is a macOS tool for the Harmonix Wii drum controller (USB
vendor `0x1bad`, product `0x0005`). Its default mode is the original HID
diagnostic: it prints input element metadata, changed raw reports, and changed
element values. MIDI mode creates a CoreMIDI source or sends to an existing
MIDI destination; it does not send USB output or generate audio.

## Mac app (RB2Midi)

From the repository root:

```sh
swift run --package-path macos RB2Midi
```

- One window styled after the original RB2Midi: selected-pad header, note
  picker (MIDI 60 = C3), rotary Volume and Length knobs, a fixed-velocity
  panel, and four pad strips with hit lights and volume faders.
- File menu: New (from the defaults template), Open, Open Recent, Save and
  Save As. Saving only changes the edited values and keeps every other byte
  of the XML. You're asked to Save, Discard or Cancel before losing edits.
- Everything applies live while running, without reconnecting the
  controller. Changing or disabling a pad's note silences its old note first.
  Changing the channel or output silences sounding notes on the old one, then
  switches; if the new output can't be opened, the old one keeps working.
  Switching presets applies to the next hit (Save/Discard/Cancel still asks
  first).
- Starts Stopped and restores the last preset, output, channel, velocity and
  selected pad.
- Launched from Terminal it uses Terminal's Input Monitoring permission. If
  access is denied, the window explains what to allow. Tested only on Intel
  macOS 15.7.5.

## Build and monitor

```sh
cd macos
swift build -c release
swift run -c release drum-monitor
```

Without `--duration`, capture runs until Ctrl-C. Add `--duration 8` for an
eight-second capture. The monitor suppresses repeated identical raw reports
and prints a final count summary. For device access, launch from macOS Terminal
if a restricted runner reports HID access denied (`0xe00002e2`).

## Send MIDI

Supply an explicit existing XML preset. From the repository root, for example:

```sh
cd macos
swift run -c release drum-monitor --midi --preset ../defaults.xml
```

By default, the program publishes a virtual MIDI source named `RB2MIDI`; no
IAC driver setup is needed. To list external destinations, run
`swift run -c release drum-monitor --list-outputs`. Select a uniquely named
destination with `--output "Destination Name"`. The output name must match
exactly; missing and duplicate names are reported. Other MIDI options are:

- `--channel 1..16` selects the output channel (default `10`).
- `--velocity 1..127` sets the fixed base velocity (default `100`). The
  preset's `NoteVolume1` scales that base value for each pad and rounds it to
  an integer; a zero volume suppresses the hit. This is a fixed-velocity
  mapping and does not reproduce the Windows app's velocity response curves.
- `--duration SECONDS` stops after the requested time. Ctrl-C also stops,
  sends note-offs for active pitches, and closes CoreMIDI resources.

The program reads only the four pad groups and their `Note1`, `NoteLength1`,
and `NoteVolume1` values. `Note1=-1` disables a pad; values `0..127` are used
as MIDI notes. `NoteLength1` is preserved from XML as a normalized value and
converted with the legacy app's formula `round(exp(5*x - 3) * 1000) / 1000`
seconds. The timing examples are `0.28 -> 0.202 s`, `0.5 -> 0.607 s`, and
`0.606667 -> 1.034 s`.

This stage uses only `Note1`; it ignores `Note2`, cymbal groups, pedal input,
and the XML velocity input/output curves and randomization. The controller's
observed reports provide pad hits but no varying velocity, so every hit uses
the selected fixed base velocity and its pad's `NoteVolume1` scale. It decodes
the observed RB1 report format (27 bytes, report ID 0): bit 7 of byte 0 marks a
pad-hit report, and the low nibble identifies pad bits. Idle and marker-free
reports release held-pad state so another hit can retrigger. A MIDI process
uses the first matching controller only. Disconnect, duration end, and
Ctrl-C silence active notes; a MIDI output error stops capture after attempting
to silence them.

## Use with Logic Pro or REAPER

In Logic Pro, enable `RB2MIDI` in **Settings > MIDI > Inputs**. Create a
software instrument track, select a drum instrument that maps the preset's
notes, and record-enable the track. In REAPER, enable `RB2MIDI` under
**Preferences > Audio > MIDI Devices**, then set a track's input to
**MIDI > RB2MIDI > All channels**, arm it, enable input monitoring, and insert
a drum instrument. A custom preset can use any MIDI notes; the instrument must
map those notes to the sounds you expect, so a General MIDI drum map is not
guaranteed.

## Tested hardware

On an Intel Mac running macOS 15.7.5, the controller matched USB `1bad:0005`
and produced 27-byte report ID 0 frames. Captured pad reports were `0x84`
(red), `0x88` (yellow), `0x81` (blue), `0x82` (green), and `0x86` (red+green);
the observed idle frame began with `0x00`. No varying velocity or pedal input
was verified. The RB1 controller differs from later RB2 hardware; the
[hardware protocol notes](https://github.com/TheNathannator/PlasticBand/blob/main/Docs/Instruments/4-Lane%20Drums/PS3%20and%20Wii.md)
identify Wii `1bad:0005` as RB1 and `1bad:3110` as RB2 and later.

## Build the app

`macos/scripts/build-app.sh` (run from anywhere) builds a universal release
binary and writes `dist/RB2Midi.app`, `dist/RB2Midi.dmg` and `dist/RB2Midi.zip`
at the repo root. It signs ad-hoc by default; set `DEVELOPER_ID_IDENTITY`
(a "Developer ID Application" identity) and `NOTARY_PROFILE` (a `notarytool`
keychain profile) to sign with hardened runtime, notarize, and staple. See
[docs/INSTALL.md](docs/INSTALL.md) for end-user instructions.

## Code layout

- `RB2MidiAppCore`: app state, document flows, session coordination,
  preferences and note naming (unit-tested without hardware).
- `RB2Midi`: the AppKit window and menus hosting the SwiftUI interface.
- `DrumCore`: decoding, preset loading, `PresetDocument` (lossless editing and
  saving: only the edited `Note1`/`NoteLength1`/`NoteVolume1` values change,
  every other byte of the XML is kept), note scheduling, CoreMIDI output.
- `DrumRuntime`: shared HID + MIDI lifecycle (`DrumSession`, `MIDIEngine`,
  `DrumHIDInput`) used by the CLI and the upcoming Mac app. `DrumSession.stop()`
  silences active notes before closing MIDI output.
- `DrumMonitor`: the `drum-monitor` command-line wrapper.

## Tests

Unit suites: `Tests/DrumCoreTests` (decoder, presets, `PresetDocument`,
scheduler, delivery), `Tests/DrumRuntimeTests` (engine, live edits, session
shutdown order, device selection) and `Tests/RB2MidiAppCoreTests` (app state,
documents, sessions, preferences, note naming). Run all with `swift test --package-path macos`.
`CoreMIDIIntegrationTests.swift` is gated; to verify delivery from a virtual
source into a live CoreMIDI receiver, run:

```sh
cd macos
RUN_COREMIDI_INTEGRATION=1 swift test --filter CoreMIDIIntegrationTests/testVirtualSourceDeliversNoteOnAndNoteOffToCoreMIDIReceiver
```
