#if os(iOS)
import SwiftUI

/// Where the moon, the horizon and the controls meet on the player screen.
///
/// The seascape is drawn from fractions of the screen; the title has to land
/// on its first wave and the faders on the second. Both read their positions
/// from here, so they can't drift apart.
nonisolated struct PlayerComposition: Equatable, Sendable {
    /// Sky kept clear above the moon for a running timer's countdown.
    static let countdownHeight: CGFloat = 60

    /// Back wave's height as a fraction of the screen, from the top. Higher
    /// on short screens, which need the room for faders more than for sky.
    let horizon: Double
    /// Fraction of the screen's width.
    let moonX: Double
    /// Fraction of the screen's shorter side.
    let moonRadius: Double
    /// The first wave's calm water, in points from the top of the screen.
    let titleTop: CGFloat
    let titleHeight: CGFloat

    /// Where the faders start.
    var mixTop: CGFloat { titleTop + titleHeight }

    /// Larger lettering where the first wave is taller, as on iPad.
    var titleScale: CGFloat { min(1.4, max(1, titleHeight / 122)) }

    /// - Parameters:
    ///   - screen: the whole screen, safe areas included.
    ///   - topInset: safe area at the top.
    ///   - paneX: left edge of the pane the moon belongs to.
    ///   - paneWidth: that pane's width (the screen's, in one column).
    init(screen: CGSize, topInset: CGFloat, paneX: CGFloat = 0, paneWidth: CGFloat) {
        let height = max(screen.height, 1)
        horizon = height < 720 ? 0.31 : 0.35
        let horizonY = height * horizon
        let span = height - horizonY

        moonX = screen.width > 0 ? (paneX + paneWidth / 2) / screen.width : 0.5

        // A playing moon's top edge is 2.55 radii above the horizon.
        let sky = horizonY - topInset - Self.countdownHeight
        let radius = max(24, min(0.17 * min(paneWidth, height), sky / 2.55))
        moonRadius = screen.width > 0 ? radius / min(screen.width, height) : 0.17

        // The shader puts the first crest 0.02 of the span below the horizon
        // and the second 0.255, each rocking by a few hundredths.
        titleTop = horizonY + 0.055 * span
        titleHeight = 0.195 * span
    }
}

extension SeascapePalette {
    /// Text written on the first wave. That wave is mid-toned at night, so
    /// cream washes out on it and the deepest water's color doesn't.
    nonisolated func inkOnFirstWave(isDark: Bool) -> SeascapeRGB {
        isDark ? waves[3] : SeascapeRGB(0.110, 0.100, 0.088)
    }
}
#endif
