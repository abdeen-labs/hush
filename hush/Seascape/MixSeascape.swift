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

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: SeascapeState {
        var state = SeascapeState(sources: viewModel.activeSources, isDark: colorScheme == .dark)
        let timer = viewModel.timerState
        state.altitude = SeascapeState.altitude(
            isPlaying: viewModel.isPlaying,
            timerRemaining: timer.isRunning ? 1 - timer.progress : nil
        )
        state.moonX = moonX
        state.horizon = horizon
        state.moonRadius = moonRadius
        return state
    }

    var body: some View {
        let state = state
        SeascapeView(state: state, isAnimating: viewModel.isPlaying && isVisible)
            .animation(reduceMotion ? .easeInOut(duration: 0.3) : .smooth(duration: 1.6), value: state)
    }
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
