# RB2Midi Feature Comparison

Status as of 14 December 2026.

The Mac version covers the four-pad workflow with a native app (`RB2Midi`)
and the `drum-monitor` command-line tool. Velocity curves and randomization
were dropped as not needed. Menu-bar mode and a double-click `.app` remain.

This compares the [original RB2Midi v0.48 feature list](https://www.mattgrounds.com/rb2midi/)
with the [current Mac implementation](macos/README.md).

| Feature | Original RB2Midi | Mac version achieved |
|---|---|---|
| Convert drum hits to MIDI | Supported | Working, including repeated and simultaneous hits |
| Controller compatibility | Several Rock Band controller variants | Your Wii RB1 controller (`1bad:0005`) |
| Choose MIDI output | Graphical selection | App routing menu/popover, or CLI options |
| Route MIDI to music software | Uses a MIDI loopback driver | Built-in virtual input: `RB2MIDI` |
| Assign notes to pads | Editable through interface | App note picker, editable live while playing |
| Configure note lengths | Supported | Length knob with real durations; original timing conversion |
| Control velocity | Configurable | Fixed base velocity, scaled by each pad's saved volume |
| Hit-strength sensitivity | Four levels on compatible RB2 kits | Unavailable from your RB1 hardware |
| Velocity curves | Supported | Dropped (not needed) |
| Randomize velocity | Supported | Dropped (not needed) |
| Load presets | Supported | All 10 existing XML files load; primary pad settings only |
| Save presets | Supported | Save / Save As; every unedited byte is preserved |
| Cymbal controls | Supported | Outside the current four-pad scope |
| Pedal and hi-hat functions | Supported | Excluded because you have no pedal |
| Graphical interface | Supported | Native app styled after the original, four pads |
| Minimize to system tray | Supported | No Mac menu-bar equivalent yet |

## Additional Mac features

The Mac version also provides:

- Raw input diagnostics.
- Configurable MIDI channels.
- Automatic note-offs.
- Cleanup on disconnect or shutdown.

## Validation completed

- 103 unit tests pass (Phases 1-3), plus the gated CoreMIDI delivery test.
- Actual CoreMIDI note-on and note-off delivery was verified.
- Live pad-to-MIDI conversion was verified.

Sound playback inside Logic Pro or REAPER has not yet been verified end to end.

## Recommended next additions

For your setup, the most useful next additions are:

1. On-screen test-hit buttons and live routing/preset switching (Phase 4).
2. Menu-bar control and a double-click `.app` (Phase 5).
3. Confirming audible playback in Logic Pro and REAPER (Phase 7).

The original app also lacks hit-strength sensitivity when used with an RB1 kit,
so that limitation is shared by your hardware. See the
[original hardware notes](https://www.mattgrounds.com/rb2midi/).
