#if os(iOS)
import SwiftUI

/// How far the mix has scrolled over the seascape. Held apart from the
/// player's own state so a scroll only redraws what reads it.
@Observable
final class PlayerScroll {
    /// 0 at rest, 1 once the content has covered the scene.
    private(set) var depth: Double = 0

    nonisolated private static let distance: CGFloat = 170

    /// Stepped, so a fast scroll doesn't publish every frame.
    nonisolated static func depth(forOffset offset: CGFloat) -> Double {
        (min(1, max(0, Double(offset / distance))) * 24).rounded() / 24
    }

    func update(offset: CGFloat) {
        let new = Self.depth(forOffset: offset)
        if new != depth { depth = new }
    }
}

/// The seascape behind the whole player, dimmed as content scrolls over it.
struct PlayerBackdrop: View {
    let viewModel: PlayerViewModel
    let composition: PlayerComposition
    let scroll: PlayerScroll
    /// Dimmed even at rest, for text too large to sit on one wave.
    let isAlwaysDimmed: Bool
    let isVisible: Bool
    var opening: SeascapeOpening?

    private var dim: Double {
        isAlwaysDimmed ? 0.58 : 0.55 * scroll.depth
    }

    var body: some View {
        MixSeascape(
            viewModel: viewModel,
            moonX: composition.moonX,
            horizon: composition.horizon,
            moonRadius: composition.moonRadius,
            isVisible: isVisible,
            opening: opening
        )
        .overlay(HushPalette.background.opacity(dim))
        .ignoresSafeArea()
    }
}

/// Lets scrolled content fade out under the clock instead of running
/// through it.
struct PlayerTopFade: View {
    let viewModel: PlayerViewModel
    let scroll: PlayerScroll
    let topInset: CGFloat
    /// The split's scene list scrolls on its own, so the fade can't wait for
    /// the mix to move.
    var isAlwaysOn = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sky = viewModel.palette(for: colorScheme).skyTop.color
        LinearGradient(
            stops: [
                .init(color: sky.opacity(0.92), location: 0),
                .init(color: sky.opacity(0.75), location: 0.6),
                .init(color: sky.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .animation(HushMotion.sea(reduceMotion: reduceMotion), value: sky)
        // Always on, it must stop short of the countdown at the pane's top.
        .frame(height: isAlwaysOn ? (topInset > 0 ? topInset + 6 : 0) : topInset + 22)
        .opacity(isAlwaysOn ? 1 : scroll.depth)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
