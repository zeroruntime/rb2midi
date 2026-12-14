import DrumCore
import RB2MidiAppCore
import SwiftUI

/// Compact top bar: Start/Stop, connection status, and a routing summary
/// button that opens the routing popover.
struct SessionBar: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingRouting = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.isRunning ? model.stop() : model.start()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: model.isRunning ? "stop.fill" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(model.isRunning ? "Stop" : "Start")
                }
                .frame(width: 62)
            }
            .buttonStyle(StartStopButtonStyle(running: model.isRunning))
            .help(model.isRunning ? "Stop listening (silences notes)" : "Start listening for the drum controller")
            .accessibilityLabel(model.isRunning ? "Stop session" : "Start session")

            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1))
                    .shadow(color: statusColor.opacity(model.isRunning ? 0.9 : 0), radius: 3)
                Text(model.sessionState.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(model.sessionState.isError ? Color(red: 1, green: 0.55, blue: 0.45) : Theme.label)
                    .lineLimit(1)
            }
            .help(model.sessionState.detail)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Status: \(model.sessionState.title)")
            .accessibilityHint(model.sessionState.detail)

            Spacer(minLength: 6)

            Button { showingRouting.toggle() } label: {
                HStack(spacing: 5) {
                    if !model.outputIsAvailable {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    }
                    if model.routingLocked {
                        Image(systemName: "lock.fill").font(.system(size: 9))
                    }
                    Text(model.routingSummary).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.label)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(model.routingLocked ? AppModel.lockedExplanation : "MIDI output, channel, and fixed velocity")
            .accessibilityLabel("Routing: \(model.routingSummary)")
            .popover(isPresented: $showingRouting, arrowEdge: .bottom) {
                RoutingPopover().environmentObject(model)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(LinearGradient(colors: [Color(white: 0.20), Theme.sessionBar], startPoint: .top, endPoint: .bottom))
        .overlay(Rectangle().fill(Color.black).frame(height: 1), alignment: .bottom)
    }

    private var statusColor: Color {
        switch model.sessionState {
        case .stopped: Color(white: 0.45)
        case .listening, .controllerDisconnected: .orange
        case .controllerConnected: Color(red: 0.3, green: 0.9, blue: 0.4)
        case .accessDenied, .inputError, .outputError: .red
        }
    }
}

struct StartStopButtonStyle: ButtonStyle {
    let running: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(.white)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(running
                          ? LinearGradient(colors: [Color(red: 0.85, green: 0.28, blue: 0.25), Color(red: 0.55, green: 0.12, blue: 0.10)],
                                           startPoint: .top, endPoint: .bottom)
                          : LinearGradient(colors: [Color(red: 0.30, green: 0.70, blue: 0.35), Color(red: 0.13, green: 0.42, blue: 0.18)],
                                           startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.7), lineWidth: 1))
            .brightness(configuration.isPressed ? -0.12 : 0)
    }
}

/// Output, channel, and fixed base velocity. Locked while running.
struct RoutingPopover: View {
    @EnvironmentObject private var model: AppModel
    @State private var velocityText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MIDI output").panelLabel(size: 13)
            VStack(alignment: .leading, spacing: 4) {
                outputRow(.virtualSource, available: true)
                ForEach(model.destinationNames, id: \.self) { name in
                    outputRow(.destination(name), available: true)
                }
                if case .destination(let name) = model.output, !model.outputIsAvailable {
                    outputRow(.destination(name), available: false)
                }
                if model.destinationNames.isEmpty {
                    Text("No existing MIDI destinations found.")
                        .font(.system(size: 11)).foregroundColor(Theme.secondaryLabel)
                }
            }
            Button("Refresh Destinations") { model.refreshDestinations() }
                .buttonStyle(MetalButtonStyle())

            Divider()
            HStack {
                Text("Channel").panelLabel().frame(width: 92, alignment: .leading)
                Picker("Channel", selection: Binding(get: { model.channel }, set: { model.setChannel($0) })) {
                    ForEach(1...16, id: \.self) { Text("\($0)").tag($0) }
                }
                .labelsHidden()
                .frame(width: 70)
            }
            HStack {
                Text("Fixed velocity").panelLabel().frame(width: 92, alignment: .leading)
                TextField("1\u{2013}127", text: $velocityText, onCommit: commitVelocity)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 50)
                    .accessibilityLabel("Fixed base velocity")
                Stepper("Fixed velocity",
                        value: Binding(get: { model.baseVelocity }, set: { model.setBaseVelocity($0); velocityText = "\($0)" }),
                        in: 1...127)
                    .labelsHidden()
            }
            Text("Each pad's volume scales this velocity.")
                .font(.system(size: 10)).foregroundColor(Theme.secondaryLabel)
            if model.routingLocked {
                Label(AppModel.lockedExplanation, systemImage: "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(red: 1, green: 0.8, blue: 0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabledRouting(model.routingLocked)
        .padding(14)
        .frame(width: 300)
        .background(LinearGradient(colors: [Theme.panelTop, Theme.panelBottom], startPoint: .top, endPoint: .bottom))
        .onAppear {
            model.refreshDestinations()
            velocityText = "\(model.baseVelocity)"
        }
    }

    private func outputRow(_ selection: OutputSelection, available: Bool) -> some View {
        let selected = model.output == selection
        return Button { model.setOutput(selection) } label: {
            HStack(spacing: 6) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundColor(selected ? Theme.cyan : Theme.secondaryLabel)
                Text(AppModel.label(for: selection, available: available))
                    .foregroundColor(available ? Theme.label : .orange)
                    .lineLimit(1)
            }
            .font(.system(size: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func commitVelocity() {
        if let value = Int(velocityText.trimmingCharacters(in: .whitespaces)) { model.setBaseVelocity(value) }
        velocityText = "\(model.baseVelocity)"
    }
}

private extension View {
    /// Disables the routing controls but keeps the explanation readable.
    @ViewBuilder
    func disabledRouting(_ locked: Bool) -> some View {
        self.environment(\.isEnabled, !locked)
    }
}
