import SwiftUI

/// The seascape at a given state. Animates between states, and moves on its
/// own while `isAnimating`.
///
/// Costs nothing at rest: paused, off screen, or under Reduce Motion it's a
/// still image, and the clock picks up where it stopped.
struct SeascapeView: View {
    var state: SeascapeState
    var isAnimating = true
    /// Where a still seascape stops the clock. Give each scene card its own,
    /// so two cards with the same mood don't share the same waves.
    var phase: Double = 0
    /// Someone else's clock, to carry on from the wave they stopped at.
    var sharedClock: SeascapeClock?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = SeascapeClock()

    private var isMoving: Bool {
        #if os(macOS)
        // A Mac window keeps moving while another app is in front; the
        // window's own visibility pauses it (see `HushWindowVisibility`).
        isAnimating && !reduceMotion
        #else
        isAnimating && !reduceMotion && scenePhase == .active
        #endif
    }

    private var frameInterval: Double {
        ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.0 / 15 : 1.0 / 30
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: !isMoving)) { timeline in
            SeascapeSurface(state: state, time: phase + (sharedClock ?? clock).advance(to: timeline.date, moving: isMoving))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Elapsed drawing time that only counts while the scene is moving, so a
/// pause never makes the waves jump. A class: it's written during body
/// evaluation and must not trigger another one.
final class SeascapeClock {
    private var elapsed: Double = 0
    private var last: Date?

    func advance(to date: Date, moving: Bool) -> Double {
        defer { last = moving ? date : nil }
        if moving, let last {
            // A long gap is the app coming back, not time spent on screen.
            elapsed += min(max(0, date.timeIntervalSince(last)), 0.1)
        }
        return elapsed
    }
}

/// Animates only where the moon and horizon sit, with whatever animation the
/// layout around the sea is using.
struct SeascapeComposing<Sea: View>: View, Animatable {
    var composition: SeascapeComposition
    @ViewBuilder let sea: (SeascapeComposition) -> Sea

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(composition.moonX, AnimatablePair(composition.horizon, composition.moonRadius)) }
        set {
            composition.moonX = newValue.first
            composition.horizon = newValue.second.first
            composition.moonRadius = newValue.second.second
        }
    }

    var body: some View { sea(composition) }
}

private struct SeascapeSurface: View, Animatable {
    var state: SeascapeState
    let time: Double

    var animatableData: SeascapeVector {
        get { state.vector }
        set {
            // The composition has its own animation, or none: see
            // `SeascapeComposing`.
            let composition = state.composition
            state.vector = newValue
            state.composition = composition
        }
    }

    var body: some View {
        let uniforms = state.vector.values.map { Float($0) }
        Rectangle()
            .fill(state.palette.skyTop.color)
            .visualEffect { content, proxy in
                content.colorEffect(ShaderLibrary.seascape(
                    .float2(proxy.size),
                    .float(time),
                    .floatArray(uniforms)
                ))
            }
    }
}
