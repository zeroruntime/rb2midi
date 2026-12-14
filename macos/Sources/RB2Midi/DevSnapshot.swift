#if DEBUG
import AppKit
import DrumCore
import RB2MidiAppCore
import SwiftUI

/// Development aid (debug builds only): renders the live window content to a
/// PNG without Screen Recording permission.
///
///   RB2MIDI_SNAPSHOT=/path/out.png        write a snapshot, then quit
///   RB2MIDI_SNAPSHOT_ACTIONS=...          comma-separated, applied first:
///       select:<red|yellow|blue|green>, disable:<pad>, volume:<pad>:<0..1>,
///       hit:<pad>, state:<error|denied>, start
///   RB2MIDI_DEFAULTS_SUITE=name           use a separate preferences domain
///
/// Edits only change the in-memory document; nothing is saved.
@MainActor
enum DevSnapshot {
    static var defaultsSuite: UserDefaults {
        guard let name = ProcessInfo.processInfo.environment["RB2MIDI_DEFAULTS_SUITE"],
              let suite = UserDefaults(suiteName: name) else { return .standard }
        return suite
    }

    static func runIfRequested(window: NSWindow, model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["RB2MIDI_SNAPSHOT"] else { return }
        let actions = (env["RB2MIDI_SNAPSHOT_ACTIONS"] ?? "").split(separator: ",").map(String.init)
        for action in actions where !action.hasPrefix("hit:") {
            apply(action, model: model)
        }
        // Hits flash briefly, so record them just before capturing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            for action in actions where action.hasPrefix("hit:") { apply(action, model: model) }
        }
        var extras: [(String, NSWindow)] = []
        if env["RB2MIDI_SNAPSHOT_PANELS"] != nil {
            let pad = model.selectedPad
            extras.append(("picker", panelWindow(NotePicker(pad: pad, currentNote: model.note(for: pad)) { _ in }
                .environmentObject(model))))
            extras.append(("routing", panelWindow(RoutingPopover().environmentObject(model))))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            write(window: window, to: URL(fileURLWithPath: path))
            for (name, extra) in extras {
                write(window: extra, to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-\(name).png")))
            }
            guard env["RB2MIDI_SNAPSHOT_STAY"] == nil else { return }
            if model.isDirty {
                exit(0) // Scripted edits are discarded without prompting.
            } else {
                NSApp.terminate(nil) // Normal quit path, including the ordered session stop.
            }
        }
    }

    private static func panelWindow<V: View>(_ view: V) -> NSWindow {
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        return window
    }

    private static func pad(_ name: Substring) -> DrumPad? {
        DrumPad.allCases.first { $0.displayName == name }
    }

    private static func apply(_ action: String, model: AppModel) {
        let parts = action.split(separator: ":")
        guard let verb = parts.first else { return }
        switch verb {
        case "select": if parts.count > 1, let p = pad(parts[1]) { model.select(p) }
        case "disable": if parts.count > 1, let p = pad(parts[1]) { model.setNote(nil, for: p) }
        case "volume":
            if parts.count > 2, let p = pad(parts[1]), let v = Double(parts[2]) { model.setVolume(v, for: p) }
        case "hit": if parts.count > 1, let p = pad(parts[1]) { model.activity.record([p]) }
        case "start": model.start()
        case "state":
            model.debugSetState(parts.count > 1 && parts[1] == "denied"
                                ? .accessDenied
                                : .outputError("MIDI output failed: example transport error. The session stopped; press Start to try again."))
        default: break
        }
    }

    private static func write(window: NSWindow, to url: URL) {
        guard let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}
#endif
