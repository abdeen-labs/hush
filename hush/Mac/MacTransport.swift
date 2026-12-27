#if os(macOS)
import SwiftUI

/// Play, the scenes either side, drift and the timer, in one piece of glass.
struct MacTransport: View {
    @Bindable var model: MacModel

    private var player: PlayerViewModel { model.player }

    var body: some View {
        HStack(spacing: 6) {
            Toggle(isOn: Binding(get: { player.isDriftEnabled }, set: { player.isDriftEnabled = $0 })) {
                Label("Drift", systemImage: "water.waves")
            }
            .toggleStyle(MacDockToggleStyle())
            .help("Let each level wander slowly on its own")

            Spacer(minLength: 0)

            Button { player.cyclePreset(forward: false) } label: {
                Image(systemName: "backward.end.fill")
            }
            .buttonStyle(MacDockIconButtonStyle())
            .help("Previous scene")
            .accessibilityLabel("Previous scene")

            MacPlayButton(player: player, diameter: 52)
                .padding(.horizontal, 6)

            Button { player.cyclePreset(forward: true) } label: {
                Image(systemName: "forward.end.fill")
            }
            .buttonStyle(MacDockIconButtonStyle())
            .help("Next scene")
            .accessibilityLabel("Next scene")

            Spacer(minLength: 0)

            MacTimerButton(model: model)
        }
        .padding(.horizontal, 10)
        .frame(width: 400, height: 68)
        .hushGlass(in: Capsule())
    }
}

/// The moon you press: cream at night, the water's color by day, when cream
/// would vanish into the sky.
struct MacPlayButton: View {
    let player: PlayerViewModel
    let diameter: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    static func fill(for player: PlayerViewModel, in colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? HushPalette.accent : player.palette(for: .light).faderTint
    }

    var body: some View {
        Button { player.togglePlayback() } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: diameter * 0.38, weight: .bold))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .foregroundStyle(HushPalette.onAccent)
                .frame(width: diameter, height: diameter)
                .background(Self.fill(for: player, in: colorScheme), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(HushPrimaryButtonStyle())
        .disabled(player.activeSources.isEmpty)
        .opacity(player.activeSources.isEmpty ? 0.5 : 1)
        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
    }
}

struct MacDockIconButtonStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(HushPalette.textPrimary)
            .frame(width: 36, height: 36)
            .background(HushPalette.textPrimary.opacity(isHovering ? 0.1 : 0), in: Circle())
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .onHover { isHovering = $0 }
            .animation(HushMotion.quick, value: isHovering)
            .animation(HushMotion.quick, value: configuration.isPressed)
    }
}

/// Icon and word; on, it fills and reads as pressed in.
struct MacDockToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            MacDockCapsule(isOn: configuration.isOn) { configuration.label.labelStyle(.titleAndIcon) }
        }
        .buttonStyle(HushPressButtonStyle())
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct MacDockCapsule<Content: View>: View {
    let isOn: Bool
    @ViewBuilder let content: Content

    @State private var isHovering = false

    var body: some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HushPalette.textPrimary)
            .lineLimit(1)
            .frame(minWidth: 68)
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(HushPalette.textPrimary.opacity(isOn ? 0.16 : (isHovering ? 0.1 : 0)), in: Capsule())
            .overlay(Capsule().strokeBorder(HushPalette.textPrimary.opacity(isOn ? 0.35 : 0), lineWidth: 1))
            .animation(HushMotion.quick, value: isOn)
            .animation(HushMotion.quick, value: isHovering)
            .contentShape(Capsule())
            .onHover { isHovering = $0 }
    }
}

// MARK: - Timer

/// Opens the timer; while one runs, it's the countdown.
struct MacTimerButton: View {
    @Bindable var model: MacModel

    private var timer: TimerState { model.player.timerState }

    var body: some View {
        Button { model.isTimerShown.toggle() } label: {
            MacDockCapsule(isOn: timer.isRunning) {
                Label(timer.isRunning ? timer.displayTime : "Timer", systemImage: "timer")
                    .monospacedDigit()
            }
        }
        .buttonStyle(HushPressButtonStyle())
        .accessibilityLabel("Timer")
        .accessibilityValue(timer.isRunning ? TimerSpeech.remaining(timer.remainingSeconds) : "Off")
        .popover(isPresented: $model.isTimerShown, arrowEdge: .top) {
            MacTimerPanel(player: model.player) { model.isTimerShown = false }
        }
    }
}

struct MacTimerPanel: View {
    let player: PlayerViewModel
    var onStart: () -> Void = {}

    static let customRange = 1...720

    @State private var customMinutes: Int

    init(player: PlayerViewModel, onStart: @escaping () -> Void = {}) {
        self.player = player
        self.onStart = onStart
        _customMinutes = State(initialValue: max(1, Int(player.lastTimerDuration / 60)))
    }

    private var timer: TimerState { player.timerState }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if timer.isRunning {
                HStack(alignment: .firstTextBaseline) {
                    Text(timer.displayTime)
                        .font(.system(size: 34, weight: .semibold, design: .serif))
                        .monospacedDigit()
                        .accessibilityLabel(TimerSpeech.remaining(timer.remainingSeconds))
                    Spacer()
                    Button("Stop") { player.stopTimer() }
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(TimerDuration.allCases) { duration in
                    MacChoiceChip(
                        text: duration.label,
                        isSelected: timer.isRunning && timer.selectedDuration == duration.seconds
                    ) { start(minutes: duration.rawValue) }
                }
            }

            HStack(spacing: 6) {
                TextField("Minutes", value: $customMinutes, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 52)
                    .onSubmit { start(minutes: customMinutes) }
                Stepper("Minutes", value: $customMinutes, in: Self.customRange, step: 5)
                    .labelsHidden()
                Text("min")
                    .foregroundStyle(.secondary)
                Spacer()
                Button(timer.isRunning ? "Restart" : "Start") { start(minutes: customMinutes) }
                    .keyboardShortcut(.defaultAction)
            }

            Toggle("Chime at the end", isOn: Binding(
                get: { timer.playChimeOnEnd },
                set: { timer.playChimeOnEnd = $0; player.persistTimerPreferences() }
            ))
            .toggleStyle(.checkbox)
        }
        .padding(16)
        .frame(width: 260)
    }

    private func start(minutes: Int) {
        let minutes = min(max(minutes, Self.customRange.lowerBound), Self.customRange.upperBound)
        customMinutes = minutes
        player.startTimer(duration: TimeInterval(minutes) * 60)
        onStart()
    }
}
#endif
