# RB2Midi Feature Comparison

Status as of 14 December 2026.

The Mac version now covers the core four-pad MIDI workflow. Full feature parity
still needs graphical controls, preset saving, and advanced velocity features.

This compares the [original RB2Midi v0.48 feature list](https://www.mattgrounds.com/rb2midi/)
with the [current Mac implementation](macos/README.md).

| Feature | Original RB2Midi | Mac version achieved |
|---|---|---|
| Convert drum hits to MIDI | Supported | Working, including repeated and simultaneous hits |
| Controller compatibility | Several Rock Band controller variants | Your Wii RB1 controller (`1bad:0005`) |
| Choose MIDI output | Graphical selection | Implemented through command-line options |
| Route MIDI to music software | Uses a MIDI loopback driver | Built-in virtual input: `RB2MIDI` |
| Assign notes to pads | Editable through interface | Loaded from XML presets; no graphical editor yet |
| Configure note lengths | Supported | Original timing conversion preserved |
| Control velocity | Configurable | Fixed base velocity, scaled by each pad's saved volume |
| Hit-strength sensitivity | Four levels on compatible RB2 kits | Unavailable from your RB1 hardware |
| Velocity curves | Supported | Not implemented |
| Randomize velocity | Supported | Not implemented |
| Load presets | Supported | All 10 existing XML files load; primary pad settings only |
| Save presets | Supported | Not implemented |
| Cymbal controls | Supported | Outside the current four-pad scope |
| Pedal and hi-hat functions | Supported | Excluded because you have no pedal |
| Graphical interface | Supported | Terminal interface only |
| Minimize to system tray | Supported | No Mac menu-bar equivalent yet |

## Additional Mac features

The Mac version also provides:

- Raw input diagnostics.
- Configurable MIDI channels.
- Automatic note-offs.
- Cleanup on disconnect or shutdown.

## Validation completed

- 19 unit tests passed.
- Actual CoreMIDI note-on and note-off delivery was verified.
- Live pad-to-MIDI conversion was verified.

Sound playback inside Logic Pro or REAPER has not yet been verified end to end.

## Recommended next additions

For your setup, the most useful next additions are:

1. A graphical interface.
2. Pad editing controls.
3. Preset loading and saving controls.

The original app also lacks hit-strength sensitivity when used with an RB1 kit,
so that limitation is shared by your hardware. See the
[original hardware notes](https://www.mattgrounds.com/rb2midi/).
