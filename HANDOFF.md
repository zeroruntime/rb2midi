# RB2Midi macOS handoff

> **Superseded in part.** This describes the state before Phases 1-3. For current
> architecture, test counts and status see [PROGRESS.md](PROGRESS.md),
> [macos/README.md](macos/README.md) and [the Phase 3 plan](PHASE_3_MAC_APP_PLAN.md).
> Hardware facts, the timing formula and the runtime invariants below still apply.

Updated: 14 December 2026.

## Start here

The project now has a working native macOS command-line replacement for the
core four-pad MIDI workflow. The original Windows program's source is absent;
the Mac implementation was built in Swift, not recompiled from the `.exe`.

Read these first:

- [Feature comparison](RB2MIDI_FEATURE_COMPARISON.md)
- [Mac usage and setup](macos/README.md)
- [Package manifest](macos/Package.swift)

The latest user request was to save the comparison and prepare this handoff
because they were running out of session limits. No further implementation is
requested by this handoff itself.

## User requirements and approval boundaries

- The user wants to use RB2Midi on their Intel Mac and keep behavior aligned
  with the original application, especially existing XML presets.
- They own a Nintendo Wii Rock Band drum kit. Its USB ID identifies the
  original Wii RB1 model, not the later wireless RB2 model.
- They have **no pedal**. Do not treat missing pedal support as an outstanding
  requirement for their setup.
- They have both **Logic Pro and REAPER**.
- They personally ran the input monitor and saw captures in Terminal.
- Completed, approved stages: input monitor, then MIDI output with preset
  compatibility. A GUI was discussed as a next stage but has **not** received
  an implementation plan and approval.

The user's supplied AGENTS instructions require a plan before modifying
existing code or doing substantial/architectural work. Give scope, expected
files, approach, assumptions, risks, and questions, then wait for explicit
approval: Proceed, Go ahead, Implement, or Approved. Do not treat this handoff
as approval for the GUI or another feature stage.

Their instructions also reference `/Users/user/.codex/SUBAGENT_ROUTING.md`.
Read applicable instructions in the next session; they prefer bounded
delegation and independent behavioral validation. Preserve unrelated changes.

## Workspace and environment

- Workspace: `/Users/user/Workspace/rb2midi`
- Tested host: Intel `x86_64`, macOS `15.7.5`.
- Installed toolchain during development: Apple Swift `6.2.4`, Xcode installed.
- Swift package tools version: `5.9`; declared deployment minimum: macOS 12.
  Only the stated Intel host was tested. Do not claim Apple Silicon or other
  macOS releases have been validated.
- There was no `.git` metadata when inspected. No commit or push was made.
- The root Windows executable, UI assets, XML presets, and license were kept.

The original `rb2midiwx.exe` is a 32-bit Windows PE executable, version 0.48.
It imports Windows HID and MIDI APIs, including `HID.DLL`, `SETUPAPI.dll`, and
`WINMM.dll`. The root folder contains no original application source/build
project. Keep the original MIT license and author attribution intact.

## What is implemented

- Default diagnostic mode: connected-device information, input element
  metadata, changed raw reports and input values, timestamps, and totals.
- `--midi` mode: convert pad hits into MIDI using an explicit XML preset.
- Default virtual CoreMIDI source: **RB2MIDI**; no IAC setup required.
- Optional existing MIDI destination selected by exact, unique name.
- MIDI channel selection, default 10; fixed base velocity, default 100.
- Four primary pad note assignments, legacy note lengths, and simplified
  per-pad volume scaling loaded from XML.
- Disabled pads, repeated hits, simultaneous pad bits, and safe retriggering.
- Note-offs on disconnect, Ctrl-C, duration end, and output-failure cleanup.
- Output failures stop capture and return a nonzero process exit.
- First matching controller only in MIDI mode.

Not implemented:

- GUI, macOS app bundle, menu-bar controls, installer, or double-click launch.
- Graphical pad editing, preset saving, or live preset switching.
- Pedal/cymbal controls and secondary `Note2` behavior.
- Original velocity curves or randomization.
- Broader controller support beyond the observed Wii RB1 report format.

The actual drum/percussion sounds come from the instrument in Logic or REAPER,
not this program. Custom preset notes need a matching instrument mapping.
End-to-end audible playback in either DAW has not yet been verified.

## File map

| File | Responsibility |
|---|---|
| `macos/Package.swift` | `drum-monitor` executable, `DrumCore` library, test target |
| `macos/Sources/DrumMonitor/main.swift` | CLI, HID manager, first-device selection, main run loop, MIDI controller, shutdown |
| `macos/Sources/DrumCore/DrumDecoder.swift` | Pad enum and stateful RB1 hit decoding |
| `macos/Sources/DrumCore/DrumPreset.swift` | Strict XML loading, normalized settings, velocity helper, legacy duration conversion |
| `macos/Sources/DrumCore/NoteScheduler.swift` | Deterministic MIDI events, deadlines, retriggering, active-note cleanup |
| `macos/Sources/DrumCore/MIDIEventDelivery.swift` | Best-effort batch delivery after transport errors |
| `macos/Sources/DrumCore/CoreMIDIOutput.swift` | Virtual source or existing destination; packet construction and resource ownership |
| `macos/Tests/DrumCoreTests/DrumCoreTests.swift` | Four unit-test classes, 19 tests total |
| `macos/Tests/DrumCoreTests/CoreMIDIIntegrationTests.swift` | Environment-gated actual CoreMIDI receiver test |
| `macos/README.md` | Commands, supported settings, hardware limitations, DAW setup |
| `RB2MIDI_FEATURE_COMPARISON.md` | Original-versus-Mac feature comparison |

The HID/MIDI runtime classes are still private to the executable. A future GUI
will probably need a shared service extracted from this file. Reuse DrumCore
rather than duplicating decoding, preset, scheduling, or transport logic.

## Critical hardware facts: use the observed RB1 format

Device name: `Harmonix Drum Controller for Nintendo Wii`.
Vendor ID `0x1bad`, product ID `0x0005`.

The observed reports are **27 bytes**, HID report ID **0**, without a leading
Windows-style report-ID byte in the payload. Byte 0 contains:

| Input | Pad bit | Observed byte 0 for a single hit |
|---|---|---|
| Red | `0x04` | `0x84` |
| Yellow | `0x08` | `0x88` |
| Blue | `0x01` | `0x81` |
| Green | `0x02` | `0x82` |
| Red + green | `0x06` | `0x86` |

Bit `0x80` marks a pad hit. Only rising pad bits trigger notes.
**The real release/idle frame begins with `0x00`, not `0x80`.** Valid
marker-free reports clear held-pad state without generating a hit. Ignoring
them causes repeated hits on the same pad to be lost. Malformed reports and
nonzero report IDs are ignored without mutating held state.

Generic newer PS3/Wii RB2 documentation places the marker differently. Do not
replace the proven RB1 decoder with that generic layout. The raw capture is
the authority for this device.

No varying velocity was observed. The original author's documentation also
states that RB1 pads lack velocity sensitivity. This is a hardware limitation,
not a missing curve that software can recover from these reports.

## XML compatibility and legacy timing

All 10 existing repository XML presets were successfully loaded in tests.
Only `RedPad`, `YellowPad`, `BluePad`, and `GreenPad` are currently used:

- `Note1`: MIDI note 0..127; `-1` disables the pad.
- `NoteLength1`: normalized value 0..1, **not seconds**.
- `NoteVolume1`: normalized value 0..1.

`Note2` can contain a valid MIDI note such as `2`; that is not a special
disabled value. It is intentionally ignored because pedal modifiers are out
of scope. Other legacy groups and fields are ignored when loading.

The original note-length conversion was established by inspecting the binary:

```text
durationSeconds = round(exp(5 * NoteLength1 - 3) * 1000) / 1000
```

Known values: 0 -> 0.050 s; 0.28 -> 0.202 s; 0.5 -> 0.607 s;
0.606667 -> 1.034 s; 1 -> 7.389 s.

Do not repeat the earlier incorrect approximation of 1.038 s for 0.606667.

Binary evidence, if future compatibility work needs it:

- `NoteLength1` and `NoteLength2` are settings offsets `+0x30` and `+0x34`.
- Runtime path `0x40f75e–0x40f7a4` applies `exp(5*x - 3)` and passes the
  duration to `0x404c40`.
- `0x404cc8–0x404cd5` multiplies by 1000 and rounds for the MIDI queue.
- Constants: 5 at `0x53e6e8`, 3 at `0x53e6e0`, 1000 at `0x53e708`;
  `_CIexp` through `0x510508`.
- Original `NoteVolume1` at `+0x28` passes through velocity helper `0x412370`
  and further scaling/clamping. The Mac fixed-velocity scaling is deliberately
  simpler and must not be described as an exact reproduction of that curve.

Current velocity behavior: round fixed base velocity times per-pad volume,
clamped to 1..127 for a positive enabled pad. Disabled pads, zero volume, or
an invalid base velocity return no usable velocity and produce no hit.

Loading does not rewrite presets. A future preset saver should preserve
unsupported fields instead of silently deleting `Note2`, pedal, cymbal,
curve, or randomization settings. Design and test that behavior before adding
saving or round-trip editing.

## Runtime invariants: preserve these fixes

- Scheduler timestamps are supplied explicitly; runtime uses monotonic time.
- A new hit of an active pitch sends the previous note-off before its new
  note-on and replaces that pitch's deadline. An old deadline must not stop
  a newer hit.
- Keep runtime state serialized on the main run loop.
- On shutdown, silence active notes **before** closing CoreMIDI. Separate
  defers once ran in the wrong order; the current combined defer is deliberate.
- Explicit shutdown occurs before checking the failure flag, so errors during
  final flushing also produce a nonzero exit.
- If sending a batch fails, continue attempting its remaining note-offs,
  skip subsequent note-ons, then propagate the first error. Also attempt
  cleanup for notes still tracked by the scheduler. Do not discard a batch
  after its first failed off: the scheduler may already have removed the
  remaining pitches from active state.
- CoreMIDI packet buffers must remain valid through synchronous send calls.
- Standard output is line-buffered so captures piped to `tee` update live.

## Running the current version

From the repository root:

```sh
swift run --package-path macos drum-monitor
swift run --package-path macos drum-monitor --midi --preset defaults.xml
swift run --package-path macos drum-monitor --list-outputs
```

Example with a preset whose filename contains spaces:

```sh
swift run --package-path macos drum-monitor --midi --preset "myset4b worship with claves.xml"
```

Optional MIDI flags: `--output "Exact Destination Name"`, `--channel 1..16`,
`--velocity 1..127`, and `--duration SECONDS` (positive, finite).
`--midi` requires `--preset`; MIDI-specific flags require MIDI mode.
`--list-outputs` must stand alone. Without a duration, Ctrl-C stops the program.
Preset changes currently require stopping and restarting the process.

Keep it running while using `RB2MIDI` as the input on an instrument track.
Logic: enable the input under Settings > MIDI > Inputs and record-enable a
software instrument track. REAPER: enable it under Preferences > Audio > MIDI
Devices, choose that input on a track, arm, enable monitoring, and load the
appropriate instrument. See the README for more detail.

## Validation completed

Final aggregate: **19 unit tests passed**, plus **1 actual CoreMIDI receiver
test passed**. All CLI smoke checks passed. The last repairs changed the
disabled-pad helper and test fixtures; only the affected 12 tests were rerun.
The 7 unchanged decoder/delivery tests remained previously passing.

| Test class | Count | Result |
|---|---:|---|
| `DrumDecoderTests` | 5 | Pass |
| `DrumPresetTests` | 7 | Pass, including all existing XML presets |
| `NoteSchedulerTests` | 5 | Pass |
| `MIDIEventDeliveryTests` | 2 | Pass, including injected transport failures |
| `CoreMIDIIntegrationTests` | 1 | Pass, actual note-on/off reception |

CLI checks: help exits 0; missing preset, preset without MIDI mode, velocity 0,
channel 17, and a missing preset file all exit 1.

Independent source review approved the final runtime cleanup and delivery
behavior after the fixes described above.

Hardware evidence:

- Initial raw capture: 5,973 reports over 60 seconds, 42 changed reports,
  82 element changes; all four pad bits and a simultaneous hit observed.
- Native MIDI startup: loaded defaults notes 75/64/63/56, created virtual
  source, and opened the controller successfully.
- Live MIDI run: repeated green, blue, and red hits produced expected note
  numbers/durations without send errors; process exited 0.
- Actual CoreMIDI receiver test got `[0x90, 60, 100]` followed by
  `[0x80, 60, 0]`, on a temporary source, exit 0.

Do not claim actual external MIDI hardware delivery, audible DAW playback,
or measured latency benchmarks have been verified. The receiver test covers
the virtual-source path; the existing-destination path is implemented but
was not independently exercised against physical hardware.

## Test commands

From the repository root, focused unit manifest:

```sh
swift test --package-path macos --jobs 2 \
  --filter 'DrumDecoderTests|DrumPresetTests|NoteSchedulerTests|MIDIEventDeliveryTests'
```

Actual CoreMIDI receiver test (must have access to the MIDI service):

```sh
RUN_COREMIDI_INTEGRATION=1 swift test --package-path macos --jobs 2 \
  --filter 'CoreMIDIIntegrationTests/testVirtualSourceDeliversNoteOnAndNoteOffToCoreMIDIReceiver'
```

Without that environment variable the integration test skips intentionally.
Verify that it actually ran when reporting MIDI transport validation.

The corpus test currently asserts exactly 10 XML presets. If future work adds
or removes preset files, revisit that assertion while retaining coverage of
all existing files; do not make an empty corpus pass.

### Restricted Codex runner workaround

Normal Terminal commands above are preferred. In the previous restricted
session, SwiftPM sandbox/cache access failed. This isolated command worked:

```sh
CLANG_MODULE_CACHE_PATH=/private/tmp/rb2midi-validator-clang \
SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/rb2midi-validator-swift \
swift test --jobs 2 --disable-sandbox --package-path macos \
  --scratch-path /private/tmp/rb2midi-validator-build \
  --cache-path /private/tmp/rb2midi-validator-cache \
  --config-path /private/tmp/rb2midi-validator-config \
  --security-path /private/tmp/rb2midi-validator-security \
  --filter 'DrumDecoderTests|DrumPresetTests|NoteSchedulerTests|MIDIEventDeliveryTests'
```

Do not append a trailing `.` argument to these commands. That was rejected by
SwiftPM in an earlier attempt.

HID access from the restricted session returned `0xe00002e2` (not permitted)
while the device was connected. Running outside that sandbox, or from normal
macOS Terminal, succeeded. This did not require installing a Windows driver
or changing system settings. Respect the next session's approval policies
when accessing HID/CoreMIDI outside its sandbox.

Cold XCTest imports built many Apple SwiftUI/Clang/Swift overlay modules and
took many minutes with sparse SwiftPM output. A sleeping SwiftPM parent did
not mean compilation was stuck: descendant frontends were actively importing
SDK modules. Do not launch duplicate jobs against the same scratch directory,
delete useful caches, or kill the build solely because output is quiet.
Keep and poll the original execution session. A SwiftPM lock may belong to
a still-active compiler; tool session IDs may not be accessible from another
agent's context. Check actual process/cache progress before diagnosing a hang.

For context, the last affected-suite incremental rebuild took about 100 s.

## Temporary artifacts

These existed at handoff, but `/private/tmp` is disposable. Rebuild if absent:

- `/private/tmp/rb2midi-validator-build/debug/drum-monitor`
- `/private/tmp/rb2midi-validator-build/debug/DrumMonitorPackageTests.xctest`
- `/private/tmp/rb2midi-live-capture.log` — raw hardware capture.
- `/private/tmp/rb2midi-midi-live.log` — live MIDI-mode log.
- `/private/tmp/rb2midi-swift-test-sample.txt` — compiler sample showing SDK
  import work, useful only for explaining the previous cold-build delay.

No capture or test process was intentionally left running at completion.
Recheck whether the controller is connected before any new hardware test:

```sh
hidutil list | rg -i 'harmonix|nintendo|drum|0x1bad'
```

## Suggested next conversation

First present the current completed state and ask the user to approve a
specific next-stage plan. The useful next work for this user's hardware is
a GUI with four-pad editing, a preset chooser, and safe preset saving.
Packaging as a normal Mac app can follow the chosen design.

Plan how to expose the existing HID/MIDI lifecycle as a shared service,
preserve shutdown guarantees, and retain unsupported XML fields on save.
Discuss live preset changes and note flushing explicitly if proposing them.
Do not spend the next stage adding pedals, cymbals, or hit-strength sensitivity
for hardware the user does not have.

## Reference links

- [Original RB2Midi v0.48 site and feature list](https://www.mattgrounds.com/rb2midi/)
- [Hardware protocol notes](https://github.com/TheNathannator/PlasticBand/blob/main/Docs/Instruments/4-Lane%20Drums/PS3%20and%20Wii.md)
- [Logic Pro MIDI input routing](https://support.apple.com/guide/logicpro/record-multiple-midi-devices-tracks-lgcp8a4693ee/mac)
- [REAPER user guide](https://dlx.reaper.fm/userguide/html/)
