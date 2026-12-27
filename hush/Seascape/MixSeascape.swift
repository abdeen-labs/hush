import SwiftUI

/// The live backdrop: the current mix as a seascape. The moon rises on play,
/// rests on the water when paused, and sets as a timer runs out.
struct MixSeascape: View {
    let viewModel: PlayerViewModel
    /// Composition, for the space it's given.
    var moonX: Double = 0.5
    var horizon: Double = 0.46
    var moonRadius: Double = 0.17
    /// Off when the hosting window or view can't be seen.
    var isVisible = true
    /// The picture to start from: the sea of the screen this one replaces.
    var opening: SeascapeOpening?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasOpened = false

    private var isOpening: Bool { opening != nil && !hasOpened }

    private var weather: SeascapeState {
        if isOpening, let opening { return opening.state }
        var state = SeascapeState(sources: viewModel.activeSources, isDark: colorScheme == .dark)
        let timer = viewModel.timerState
        state.altitude = SeascapeState.altitude(
            isPlaying: viewModel.isPlaying,
            timerRemaining: timer.isRunning ? 1 - timer.progress : nil,
            hasSet: viewModel.hasTimerRunOut
        )
        return state
    }

    private var composition: SeascapeComposition {
        if isOpening, let opening { return opening.state.composition }
        return SeascapeComposition(moonX: moonX, horizon: horizon, moonRadius: moonRadius)
    }

    /// A second of a long timer moves the moon by less than a pixel, which
    /// lands with the next wave. A short one's steps show, so each runs into
    /// the next.
    private var tick: Animation? {
        let timer = viewModel.timerState
        return timer.isRunning && timer.selectedDuration < 600 && !reduceMotion ? .linear(duration: 1) : nil
    }

    var body: some View {
        let weather = weather
        let timer = viewModel.timerState
        SeascapeComposing(composition: composition) { composition in
            SeascapeView(
                state: weather.composed(composition),
                isAnimating: viewModel.isPlaying && isVisible,
                sharedClock: opening?.clock
            )
            .animation(HushMotion.sea(reduceMotion: reduceMotion), value: SeaChange(
                weather: weather, isPlaying: viewModel.isPlaying, timerEnd: timer.endDate,
                hasSet: viewModel.hasTimerRunOut, isOpening: isOpening
            ))
            .animation(tick, value: weather.altitude)
        }
        .task {
            guard isOpening else { return }
            withAnimation(HushMotion.sea(reduceMotion: reduceMotion)) { hasOpened = true }
        }
    }
}

/// What the sea answers with a slow change: new weather, play and pause, a
/// timer started or stopped. Not the timer's ticking: easing into every tick
/// kept the sea redrawing at full rate for as long as a timer ran.
private struct SeaChange: Equatable {
    let weather: SeascapeState
    let isPlaying: Bool
    let timerEnd: Date?
    let hasSet: Bool
    let isOpening: Bool

    init(weather: SeascapeState, isPlaying: Bool, timerEnd: Date?, hasSet: Bool, isOpening: Bool) {
        var weather = weather
        weather.altitude = 0
        self.weather = weather
        self.isPlaying = isPlaying
        self.timerEnd = timerEnd
        self.hasSet = hasSet
        self.isOpening = isOpening
    }
}

/// A sea handed from one screen to the next, down to the wave.
struct SeascapeOpening {
    let state: SeascapeState
    let clock: SeascapeClock
}

/// A scene's still portrait, for cards and lists.
struct SceneArt: View {
    let sources: [SoundSource]
    /// Any stable value; picks which moment of the sea this card shows.
    let id: UUID
    var moonX: Double = 0.72
    var horizon: Double = 0.5

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        var state = SeascapeState(sources: sources, isDark: colorScheme == .dark)
        state.altitude = 0.55
        state.moonX = moonX
        state.horizon = horizon
        return SeascapeView(state: state, isAnimating: false, phase: Double(id.uuid.0) * 1.7 + 12)
    }
}

extension SeascapePalette {
    /// The color fills and accents take over this palette: the second wave,
    /// which holds up against text in both appearances.
    nonisolated var faderTint: Color { waves[1].color }
}

extension PlayerViewModel {
    func palette(for colorScheme: ColorScheme) -> SeascapePalette {
        .palette(for: SeascapeState.mood(for: activeSources), isDark: colorScheme == .dark)
    }
}
