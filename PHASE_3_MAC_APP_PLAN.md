# Phase 3 plan: a four-pad Mac app closer to the original RB2Midi

Status: revised implementation plan, awaiting explicit approval before coding.
Prepared: 14 December 2026.

This replaces the previously pasted Phase 3 plan. The present request is to
write this plan, not implement it. Follow the user's planning/approval rules
and applicable AGENTS instructions when the next coding session begins.

## Goal

Build a compact native Mac window that preserves the recognizable structure
and visual character of RB2Midi: a dark selected-pad header, a metallic editor
panel, rotary controls, cyan note buttons, and vertical channel strips along
the bottom. Keep exactly four pads: Red, Yellow, Blue, and Green.

Add practical Mac document handling and safe live pad editing while reusing
the MIDI, HID, scheduling, and lossless preset code already implemented.

This is a four-pad adaptation of the original interface. It does not claim
pixel-perfect reproduction or verified equivalence to every original control.

## Read before implementation

- [Current progress tracker](PROGRESS.md): Phases 1+2 are already completed.
- [Mac package and user instructions](README.md).
- [Feature comparison](RB2MIDI_FEATURE_COMPARISON.md).
- [Earlier handoff](HANDOFF.md): useful hardware/timing evidence, but parts of
  its architecture and test counts have been superseded by PROGRESS.md.
- Original reference images:
  - `original_images/rb2midi48.jpg`
  - `original_images/Chase-Bethea-Image-8-min.jpg.webp`
- Original interface assets in `ui/`, including `mainpanelbg.png`,
  `toppanelbg.png`, `mixerpanelbg.png`, `knob.png`, `keyboard.png`, fader,
  note-button, arrow, and clear-note images.

Current building blocks include:

- `DrumCore.PresetDocument`: lossless editing, dirty tracking, atomic saving,
  and an embedded defaults template.
- `DrumRuntime.DrumSession`: shared ordered start/stop and event delivery.
- `DrumRuntime.MIDIEngine`: MIDI scheduling/output integration.
- `DrumRuntime.DrumHIDInput`: existing controller input and device selection.
- Existing CoreMIDI transport and `MIDIOutputPort` abstraction.

Do not reimplement these as GUI-specific copies. PROGRESS.md records 47 tests
passing after Phases 1+2 and a repaired CoreMIDI integration test; verify the
current checkout before relying on those historical results.

## Scope

Included:

- One native window, four pad strips, selected-pad editing, and live activity.
- MIDI routing controls and clear connection/session status.
- Note picker, disabled pads, rotary Volume and Length controls.
- Open/New/Recent/Save/Save As, lossless XML preservation, and dirty prompts.
- Safe application of pad edits to subsequent hits while running.
- Restored document/routing preferences and orderly shutdown.

Excluded:

- Kick, pedal, cymbal, or secondary-note controls.
- Velocity curves, randomization, or simulated hit-strength sensitivity.
- On-screen test-hit buttons; these remain a later feature.
- Live output/channel changes or live switching between preset files.
- Menu-bar mode, a distributable `.app`, signing/notarization, or an installer.

The user's kit is Wii RB1 `1bad:0005`, has four pads, and has no pedal. Its
observed reports do not provide varying hit strength. Do not add controls that
imply those missing hardware capabilities are available.

## Visual design requirements

### Overall composition

Use `original_images/rb2midi48.jpg` as the visual reference. Keep the window
compact, with roughly the reference's proportions; a starting content size
around 600 by 460 points is a design target to refine against the image.
Controls and labels must remain usable at ordinary Mac display scaling.

Preserve this hierarchy:

```text
macOS menu bar: App | File | Channel | Input | Output | Help

+--------------------------------------------------------------+
| Start / Stop    connection status          routing summary...  |
+--------------------------------------------------------------+
| RED PAD                                      MODE: PAD        |
+--------------------------------------------------------------+
|                                                              |
|  Fixed velocity display      Note: [ A#1 (46) ]  <  >  Clear   |
|  and current output value                                    |
|                              (Volume knob)   (Length knob)    |
|                                 78%             0.607 s      |
|                                                              |
+--------------------------------------------------------------+
|   RED STRIP     YELLOW STRIP     BLUE STRIP     GREEN STRIP    |
|   hit light     hit light        hit light      hit light      |
|   vertical      vertical         vertical       vertical       |
|   fader         fader            fader          fader          |
|   [R Pad]       [Y Pad]          [B Pad]         [G Pad]         |
+--------------------------------------------------------------+
```

This is a structural guide, not a final pixel specification. Keep routing
controls compact so the selected-pad editor and bottom strips dominate.

### Styling

- Dark blue/charcoal header with a prominent white pad name.
- Brushed-metal gray editor/background treatment inspired by the supplied
  assets, with restrained borders and bevels.
- Cyan note buttons and selected-control highlights, as in the reference.
- Silver rotary knobs and fader thumbs with clear position indicators.
- Red/yellow/blue/green accents distinguish pads without relying on color
  alone: retain readable labels and selected-state outlines.
- Keep control spacing, density, alignment, and panel proportions close to
  the original while retaining readable Mac typography.
- Dialogs, menu behavior, file panels, focus, and shortcuts should follow Mac
  conventions.

SwiftUI remains the UI technology. Custom drawing/control styling is required;
default system controls alone do not meet the visual goal. Use the reference
images to guide reconstruction, not as a flattened interactive background.
Selected existing `ui/` assets may be bundled if useful, retaining the existing
attribution. Scale them cleanly or recreate their appearance in SwiftUI.

This updates the earlier layout-only reference direction: visual styling is
now part of the acceptance criteria.

## Window and controls

### Compact session bar and menus

- Start/Stop, with separate state for listening versus controller connected.
- Human-readable states: Stopped, Listening, Controller connected, Controller
  disconnected, Access denied, or MIDI output error.
- A routing summary and compact button/popover for:
  - default virtual source `RB2MIDI`;
  - existing MIDI destinations, with Refresh;
  - channel 1..16;
  - fixed base velocity 1..127.
- Channel/Input/Output menus should make these settings discoverable without
  requiring a large permanent toolbar.
- Distinguish the default virtual source from an existing destination in the
  labels. An unavailable restored destination must be shown clearly, rather
  than silently replaced with a different output.
- While running, lock output, channel, base velocity, and preset-file
  switching. Explain that stopping enables those controls.

### Selected-pad header

- Show Red Pad, Yellow Pad, Blue Pad, or Green Pad.
- Keep a small read-only `MODE: PAD` indicator if it helps match the reference.
- Do not offer cymbal or pedal modes.

### Note editor and picker

- Show both note name and MIDI number on a cyan note button.
- Use one consistent display convention: MIDI 60 = C3, 46 = A#1,
  0 = C-2, and 127 = G8. Numeric MIDI values are authoritative regardless of
  a DAW's configurable octave-label convention.
- Left/right arrows step by one semitone within 0..127.
- Clicking the note opens a compact one-octave piano picker with octave
  arrows, inspired by the supplied keyboard asset. Keep a numeric entry route
  for precise selection and accessibility.
- A clear/disable action stores `Note1=-1` and displays Disabled. Choosing a
  valid note enables the pad again. Do not confuse `Note2=2` with disabled.
- A physical hit flashes its strip but does not switch the pad being edited.
- Clicking a pad selector only selects the editor; it does not send a test
  note. Test triggers are outside this phase.

The naming convention is a proposed consistent Mac display convention. Do not
claim every original note-label edge case has already been reverse-engineered.

### Rotary Volume and Length controls

Use rotary controls, not horizontal sliders, in the selected-pad editor.

Volume:

- Edits that pad's existing `NoteVolume1` value in 0..1.
- Shows a percentage and the resulting fixed MIDI velocity.
- A positive volume uses the existing velocity helper; zero volume is silent.
- This is per-pad gain applied to the selected base velocity, not a recreation
  of the Windows velocity-response curve.

Length:

- Edits normalized `NoteLength1` while displaying the real duration.
- Reuse the established conversion, rounded to milliseconds:
  `round(exp(5*x - 3) * 1000) / 1000` seconds.
- Examples: 0.28 -> 0.202 s; 0.5 -> 0.607 s;
  0.606667 -> 1.034 s; range approximately 0.050..7.389 s.
- If duration text is editable, use the inverse relationship
  `x = (ln(seconds) + 3) / 5`, validate/clamp to the supported range, and use
  the existing document model's numeric/no-op behavior.
- Merely opening a preset or displaying rounded labels must not change its
  stored values or dirty state.

Both knobs need mouse/trackpad dragging, keyboard adjustment, focus indication,
and accessible names/current values. A modifier for fine adjustment is useful.
Numeric readouts remain visible so the settings can be understood precisely.

### Fixed-velocity panel

Retain a compact dark-blue inset panel in approximately the position occupied
by the original velocity section. Label it **Fixed velocity** and show the
selected pad's resulting velocity with a simple level display.

Do not draw a responsive velocity curve or hit-strength meter: the hardware
does not provide that data. A hit flash indicates activity only. This panel
is an intentional adaptation, not a copy of the original curve editor.

### Four vertical pad strips

- Exactly four equal-width strips, in Red/Yellow/Blue/Green order.
- Each has a label/select button, a vertical fader, and a brief hit indicator.
- The fader edits the same `NoteVolume1` as the selected-pad Volume knob.
  Knob, fader, document value, and velocity readout must stay synchronized.
- Highlight the selected strip with the reference's cyan treatment and a
  readable outline; use pad color as a secondary accent.
- Every physical decoded hit should flash independently, including when the
  pad is disabled or its volume is zero. Source this from decoded input,
  before MIDI muting; do not equate a sent note-on with physical activity.
- Repeated hits restart the brief indicator animation. Simultaneous hits
  light their strips together.

Mapping these four faders to per-pad volume is a deliberate Mac adaptation;
the exact function of every original bottom-strip control has not been
established. Do not present the adaptation as proven original behavior.

## Editing while playing: include safe live pad edits

To make the controls feel direct, bring **live edits of the four pads** into
Phase 3. The old plan's restart-to-apply behavior is superseded for pad edits.
This is a design decision for the Mac app, not a claim that the original's
complete live-edit semantics have been verified.

Recommended policy:

1. Volume and Length changes affect subsequent hits. Already sounding notes
   keep their scheduled note-off deadlines.
2. When changing a pad's note or disabling it, silence its old active pitch
   before applying the new assignment. Continue honoring other pending offs.
3. Update the validated runtime snapshot on the same serialized execution
   context as input and scheduler processing. Do not open a second HID reader
   or rebuild the MIDI connection for every knob movement.
4. If two pads share one MIDI pitch, note-off behavior follows the existing
   per-pitch scheduler. Document and test that silencing that pitch can affect
   the shared voice; do not invent independent MIDI voices that the current
   engine does not track.
5. On a transport failure, stop safely, retain the edited document, and show
   the stopped/error state. Do not leave a misleading Playing indicator.

Output/channel/base-velocity changes and opening another preset still require
Stop. Global live routing/preset changes and test-hit buttons remain Phase 4.

These requirements need small, explicit runtime APIs: the current MIDIEngine
preset is immutable. Extend the shared engine/session with validated ordered
updates and, if needed, targeted note silencing. Do not implement a second
independent scheduler in the UI.

## Preset/document behavior

- Window title shows the preset name and unsaved state.
- File menu: New, Open, Open Recent, Save, Save As, and standard shortcuts
  Command-N, Command-O, Command-S, Shift-Command-S.
- New uses the already implemented defaults template as a new document.
- Use native file panels; show readable load/save errors and leave the
  current document intact on failure or cancellation.
- Use existing `PresetDocument` editing and atomic save APIs. Do not add a
  separate XML serializer.
- Preserve all unsupported fields, comments, formatting, secondary notes,
  pedal/cymbal settings, and velocity settings according to the existing
  lossless document contract. They remain in the file even though this UI
  exposes only four primary pads.
- Opening/displaying a document never writes it. Write only after Save or
  Save As; a failed/cancelled save must not clear unsaved state.
- Save As uses the system overwrite confirmation when needed.
- Prompt Save / Discard / Cancel before replacing or closing a dirty
  document. A cancelled Quit keeps the app/session available.
- On an accepted Quit, silence notes and stop the shared session before
  disposing MIDI resources and terminating.
- Closing the main window uses the same unsaved-document prompt and ordered
  stop, then exits the app in this phase. A cancelled close keeps the window
  and session available. Background/menu-bar operation remains deferred.

## Restored settings and startup

Remember the last successfully opened/saved preset, output selection, channel,
base velocity, and selected pad. Keep application preferences separate from
the legacy XML unless an existing preset field explicitly represents them.

Proposed startup default for approval: restore the document and routing, but
start **Stopped**. The user presses Start to begin listening. This makes the
initial state clear and handles missing files/destinations without unexpected
output. Auto-start can be added later as an explicit preference; it is not
silently enabled by this plan.

Restore failures should offer recovery and a new defaults document, without
overwriting or silently substituting the user's missing/invalid preset.

## Architecture and expected files

Add:

- `macos/Sources/RB2MidiAppCore/*`: app/document state, selected pad, edits,
  unsaved prompts, session coordination, note naming, restored preferences,
  and injectable services for tests.
- `macos/Sources/RB2Midi/*`: SwiftUI app entry, compact window, editor, rotary
  controls, note picker, pad strips, menus, and small AppKit integrations where
  required for native window/file behavior.
- `macos/Sources/RB2Midi/Resources/*`: only selected assets needed at runtime,
  if asset reuse is chosen; declare SwiftPM resources explicitly.
- `macos/Tests/RB2MidiAppCoreTests/*`: meaningful app-state/document/session
  behavior tests.

Modify as needed:

- `macos/Package.swift`: add RB2MidiAppCore and RB2Midi targets/products,
  resources, dependencies, and the test target.
- `macos/Sources/DrumRuntime/MIDIEngine.swift`, `DrumSession.swift`, and input
  event exposure: shared live-pad updates and activity notifications.
- `macos/Sources/DrumCore/NoteScheduler.swift`: only if targeted note-off
  support is required; keep its existing scheduling guarantees.
- Directly affected existing runtime/core tests.
- `README.md` (moved from `macos/`), `PROGRESS.md`, `HANDOFF.md`, and the feature comparison
  after implementation/validation, so they reflect achieved behavior.

Keep the CLI and its flags working. Any changes to existing library behavior
must be covered by focused regression tests. Existing source files and root
presets belong to a shared workspace; preserve unrelated edits.

Use SwiftUI compatible with macOS 12. Keep UI/app state on the main actor and
respect the shared runtime's event ordering. The existing common-mode timer
must continue delivering note-offs during control dragging, menus, and dialogs.

## Launching and permissions

Planned development command, from the repository root:

```sh
swift run --package-path macos RB2Midi
```

Activate the application/window when launched this way so it is discoverable.
This phase does not yet promise a normal double-click `.app` experience.

Do not guarantee that launching from Terminal inherits every required
permission or prevents new prompts. Inspect actual results. A restricted
runner's HID denial is not automatically evidence that Input Monitoring is
the only fix. Show actionable access errors, distinguish an absent controller
from denied access, and document the tested launch path. Provide macOS
privacy-setting guidance only when supported by the observed failure.

## Validation and acceptance criteria

### Automated

- Note labels: 46 -> A#1, 60 -> C3, 0 -> C-2, 127 -> G8; valid stepping,
  octave boundaries, disabled state, and numeric MIDI values.
- One document model synchronizes note controls, Volume knob, strip fader,
  Length knob, dirty state, and effective-velocity display.
- Normalized length/duration conversion and no dirtying from display rounding.
- Real preset corpus opens; no-edit round trips remain byte-identical;
  edits/save/reload preserve unsupported fields and modify only intended data.
- Save/Discard/Cancel flows, failed writes, recent files, missing restored
  files/destinations, and preferences restoration.
- Live changes with an injected clock/output: future-hit updates, retained
  old deadlines, note reassignment/disable flushing, shared-pitch behavior,
  no stuck notes, and transport-error state.
- Routing/preset controls are locked while running; pad edits are live.
- Ordered Stop and accepted Quit silence notes before closing output;
  cancelled Quit does not accidentally discard edits or terminate the session.
- Existing relevant CLI/core/runtime behavior remains covered. Build a full
  affected-test manifest and run its exact selectors. Rerun the real CoreMIDI
  test when transport/session changes affect its coverage; verify it ran,
  rather than reporting an intentional gated skip as a pass.

### Visual/manual, performed by the implementing agent where possible

- Launch and inspect the actual window, not only the app-core tests.
- Compare it side by side with `original_images/rb2midi48.jpg`: dark header,
  metallic panels, cyan note controls, rotary knobs, compact proportions,
  and four vertical strips must be visibly present.
- Check selected/disabled/error states, clipping, labels, focus, keyboard
  controls, and display scaling. Capture a screenshot for user review.
- Check note-off processing while dragging a knob/fader and while a menu is
  open; the UI must not pause the runtime timer.
- Inspect unsaved and save-error dialogs without modifying root presets.

Hardware/user-assisted checks:

1. Each physical pad flashes its strip, including a muted/disabled pad;
   repeated and simultaneous hits are represented.
2. While running, change a pad note, Volume, and Length; subsequent hits use
   the new values without restarting the session.
3. Disable/reassign an active pad and confirm cleanup is correct.
4. Save As to a temporary/new file, then load it with the existing CLI and
   compare the saved mapping and preserved legacy fields.
5. If a DAW/instrument is available, confirm MIDI reception and audible output;
   otherwise record that audible playback remains unverified.

Do not require the user to do checks that the agent can perform. Do not claim
physical or audible verification from unit tests or a static screenshot.

## Risks and decisions to keep explicit

- This plan intentionally includes live pad edits previously deferred to
  Phase 4; it requires shared-runtime changes and targeted tests.
- Original live-edit semantics and every original bottom-strip function are
  not fully verified. Similarity claims must distinguish evidence from the
  deliberate four-pad Mac adaptation.
- Cosmetic controls must not mutate or quantize untouched preset values.
- Maintaining a faithful compact theme must still allow accessible labels,
  keyboard controls, readable numbers, and a visible focus state.
- macOS 12 is the declared minimum, but only the user's Intel macOS 15.7.5
  machine is currently available for validation. Do not claim wider testing.
- Existing known runtime limitations are recorded in PROGRESS.md. Do not
  silently expand this phase into unrelated controller/failure-policy work;
  assess any issue that directly blocks safe live editing and report it.
- The test toolchain previously spent many minutes building cold Apple SDK
  modules. Keep one build per scratch directory, preserve useful caches, and
  inspect actual progress before diagnosing a hang.

## Implementation handoff and approval

Recommended ownership after approval:

- One implementer owns the app/core integration and associated tests, since
  shared state, runtime updates, and views are closely coupled.
- A reviewer checks runtime ordering, XML preservation, live-edit safety,
  and maintainability.
- A separate validator runs the explicit affected test manifest and reports
  reproducible evidence. The coordinating agent performs final visual and
  hardware checks and updates documentation.

Follow current authorization for any commit or push; the pasted plan's claim
about prior commit permission is not itself a new authorization.

Before writing product code, obtain explicit approval of this revised plan.
The main assumptions presented for approval are safe live pad edits and
restoring into a Stopped state. No further design questions are required to
begin if the user approves those defaults.
