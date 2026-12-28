#if os(iOS)
import SwiftUI

/// The timer sheet. The moon is the dial: it stands as high as the length
/// you're choosing, and sets as a running timer runs out.
struct TimerView: View {
    @Bindable var viewModel: PlayerViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var customMinutes: Int
    /// Show the picker even while a timer runs (opened by a long press on
    /// the transport chip). Starting from it replaces the running timer.
    @State private var choosingDuration: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize: CGFloat = 54

    private static let longestCustom = 180
    /// Sky and first waves; the controls sit in the deep water below.
    private var skyHeight: CGFloat { dynamicTypeSize.isAccessibilitySize ? 350 : 256 }

    init(viewModel: PlayerViewModel, choosingDuration: Bool = false) {
        self.viewModel = viewModel
        _choosingDuration = State(initialValue: choosingDuration)
        // Custom starts at the last length used, within the slider's range.
        let lastMinutes = Int((viewModel.lastTimerDuration / 60).rounded())
        _customMinutes = State(initialValue: min(Self.longestCustom, max(1, lastMinutes)))
    }

    private var isCountingDown: Bool {
        viewModel.timerState.isRunning && !choosingDuration
    }

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    var body: some View {
        let palette = viewModel.palette(for: colorScheme)

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    time
                        .frame(maxWidth: .infinity, minHeight: skyHeight / 2, alignment: .leading)
                    if isCountingDown {
                        runningControls
                            .transition(.hushSwap)
                    } else {
                        durationPicker(palette)
                            .transition(.hushSwap)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(alignment: .top) { sea(palette) }
            .background(palette.waves[3].color.ignoresSafeArea())
            .navigationTitle("Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(HushPalette.textPrimary)
                }
            }
        }
        .tint(HushPalette.accentSoft)
        // The end date, not `isRunning`: replacing a running timer is a start.
        .sensoryFeedback(trigger: viewModel.timerState.endDate) { _, end in
            end == nil ? .stop : .start
        }
    }

    // MARK: Sea

    private func sea(_ palette: SeascapePalette) -> some View {
        var state = SeascapeState(sources: viewModel.activeSources, isDark: colorScheme == .dark)
        state.altitude = isCountingDown
            ? SeascapeState.altitude(isPlaying: true, timerRemaining: 1 - viewModel.timerState.progress)
            : Double(customMinutes) / Double(Self.longestCustom)
        state.moonX = 0.8
        state.horizon = 0.75
        state.moonRadius = 0.14
        return SeascapeView(state: state, isAnimating: viewModel.isPlaying)
            // Not while the slider moves it: then the moon is under your
            // finger. Nor for each second of a countdown, see `MixSeascape`.
            .animation(reduceMotion ? nil : HushMotion.tide, value: isCountingDown)
            .animation(reduceMotion ? nil : HushMotion.tide, value: viewModel.timerState.endDate)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [palette.waves[3].color.opacity(0), palette.waves[3].color],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 70)
            }
            .frame(height: skyHeight)
            .ignoresSafeArea()
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A length you're choosing follows the slider as plain text: rolling
            // digits blur until you stop.
            Text(isCountingDown ? viewModel.timerState.displayTime : "\(customMinutes) min")
                .font(.system(size: timeSize, weight: .medium, design: .serif))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(isCountingDown && !reduceMotion ? .numericText(countsDown: true) : .identity)
                .animation(reduceMotion ? nil : HushMotion.standard, value: viewModel.timerState.displayTime)
            Text(caption)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .id(isCountingDown)
        .transition(.hushSwap)
        .foregroundStyle(HushPalette.textPrimary)
        // The moon keeps the trailing side.
        .padding(.trailing, 84)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isCountingDown ? "Timer" : "Length")
        .accessibilityValue(isCountingDown
                            ? TimerSpeech.remaining(viewModel.timerState.remainingSeconds)
                            : TimerSpeech.duration(TimeInterval(customMinutes) * 60))
        .accessibilityHint(caption)
    }

    private var caption: String {
        if isCountingDown {
            return viewModel.timerState.isFadingOut ? "Fading out" : "Until moonset"
        }
        return viewModel.timerState.isRunning ? "Replaces the running timer" : "Fades out at the end"
    }

    // MARK: Controls

    private var runningControls: some View {
        VStack(spacing: 16) {
            chimeToggle
            Button {
                withAnimation(HushMotion.standard) { viewModel.stopTimer() }
            } label: {
                Text("Cancel Timer")
                    .font(.headline)
                    .foregroundStyle(HushPalette.danger)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .overlay(Capsule().strokeBorder(HushPalette.danger.opacity(0.5), lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(HushPressButtonStyle())
        }
    }

    private func durationPicker(_ palette: SeascapePalette) -> some View {
        VStack(spacing: 20) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(TimerDuration.allCases) { duration in
                    Button {
                        start(duration.seconds)
                    } label: {
                        Text(duration.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HushPalette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(palette.waves[1].color.opacity(0.34), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(HushPressButtonStyle())
                    .accessibilityHint("Starts the timer")
                }
            }

            Slider(value: Binding(
                get: { Double(customMinutes) },
                set: { customMinutes = Int($0) }
            ), in: 1...Double(Self.longestCustom), step: 1)
            .accessibilityLabel("Custom length")
            .accessibilityValue("\(customMinutes) minutes")
            // Subtle click at every 5-minute detent — enough to feel
            // tactile without being noisy.
            .sensoryFeedback(.selection, trigger: customMinutes / 5)

            Button {
                start(TimeInterval(customMinutes) * 60)
            } label: {
                Text("Start \(customMinutes)-minute timer")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(HushPalette.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(HushPalette.accent, in: Capsule())
            }
            .buttonStyle(HushPrimaryButtonStyle())

            chimeToggle
        }
    }

    private var chimeToggle: some View {
        Toggle("Chime at the end", isOn: Bindable(viewModel.timerState).playChimeOnEnd)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(HushPalette.textPrimary)
            .frame(minHeight: 44)
            .onChange(of: viewModel.timerState.playChimeOnEnd) { _, _ in
                viewModel.persistTimerPreferences()
            }
    }

    /// Start (or replace) the timer and show its countdown.
    private func start(_ duration: TimeInterval) {
        withAnimation(HushMotion.standard) {
            viewModel.startTimer(duration: duration)
            choosingDuration = false
        }
    }
}
#endif
