# Installing RB2Midi (macOS)

RB2Midi turns a Harmonix Wii Rock Band 1 drum kit into a MIDI source for
Logic Pro, REAPER, GarageBand or any other DAW.

## Requirements

- **Controller:** the Harmonix Wii Rock Band 1 drum kit, USB ID `1bad:0005`
  (plugged in through its USB dongle or cable). This is the only supported
  controller; later Rock Band 2+ kits (`1bad:3110`) are not supported.
- **macOS 12 or later.**
- **Intel or Apple Silicon.** The app is a universal binary, but it has only
  been tested on an Intel Mac running macOS 15.

## Install

1. Open `RB2Midi.dmg` and drag **RB2Midi** onto the **Applications** shortcut.
   (`RB2Midi.zip` also works: unzip it and move the app to Applications.)
2. Eject the disk image.

## First launch

The app is not signed with a paid Apple Developer ID, so macOS blocks it the
first time.

- **macOS 15 (Sequoia):** open RB2Midi once and dismiss the warning, then go to
  System Settings > Privacy & Security, scroll to the Security section, and
  click **Open Anyway** next to RB2Midi. Confirm with your password.
- **macOS 12 to 14:** right-click (or Control-click) RB2Midi in Applications,
  choose **Open**, then click **Open** in the dialog.

You only need to do this once.

### Input Monitoring

If macOS refuses access to the drum kit, RB2Midi shows "Access denied". Open
System Settings > Privacy & Security > Input Monitoring, enable **RB2Midi**
(add it with the + button if it is not listed), then press **Start** again.
You may need to quit and reopen RB2Midi.

After installing a newer version, macOS may treat it as a different app and
show "Access denied" again. In that case remove RB2Midi from the Input
Monitoring list with the − button, add the new copy, and press **Start**.

## Using it with a DAW

1. Plug in the drum kit and press **Start** in RB2Midi (or use the menu bar
   icon). The status shows "Controller connected".
2. By default RB2Midi publishes a virtual MIDI source named **RB2MIDI**. Choose
   Output in the app to send to an existing MIDI destination instead.
3. **Logic Pro:** create a software instrument or Drum Kit Designer/Drum Machine
   track; it receives from all MIDI inputs, including RB2MIDI. The default
   channel is 10.
4. **REAPER:** Preferences > Audio > MIDI Devices, enable **RB2MIDI** as an
   input; arm a track, set its input to MIDI > RB2MIDI, and monitor.
5. The drum instrument needs sounds on the notes in the preset. Notes outside
   roughly 35 to 81 are often silent on General MIDI style drum kits, so pick
   notes within that range if a pad makes no sound.

## Menu bar

RB2Midi adds an icon to the menu bar. It reflects the state (stopped,
listening, controller connected, error) and flashes briefly on each hit. Its
menu offers Start/Stop, the current preset, Open Recent, Output, Show RB2Midi
Window, and Quit.

By default, closing the window keeps RB2Midi running in the menu bar (the Dock
icon is hidden) so playing continues. Choose **Show RB2Midi Window** from the
menu bar icon to bring it back. Turn off **Keep Running in Menu Bar When Window
Is Closed** in the RB2Midi app menu if you prefer closing the window to quit
the app. Quitting always asks about unsaved preset changes.

## Uninstall

Quit RB2Midi from its menu bar icon, then drag RB2Midi from Applications to the
Trash. Optionally remove its preferences with
`defaults delete org.rb2midi.RB2Midi` and the Input Monitoring entry in System
Settings.

## License

Interface textures and the icon come from the original rb2midi 0.48 by Matthew
J. Grounds (MIT License); see `license.txt` inside the app bundle (Contents/Resources).
