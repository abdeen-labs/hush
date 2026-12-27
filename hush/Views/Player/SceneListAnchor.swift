#if os(iOS)
import SwiftUI

/// Scroll bookkeeping for keeping the scene grid still across a scene swap.
/// A class held in @State so the per-frame geometry write doesn't re-render
/// the player.
final class SceneListAnchor {
    var geometry: ScrollGeometry?
    /// Growth above the list counts as the swap's only until this moment.
    private var armedUntil: Date = .distantPast

    /// How long after a tap the panels' resize is still the swap's doing.
    static let window: TimeInterval = 0.6

    func armForSceneSwap(now: Date = .now) {
        armedUntil = now.addingTimeInterval(Self.window)
    }

    /// The offset that keeps the content below the panels where it was, or
    /// nil when nothing should move: not armed, no change, or no geometry yet.
    func compensatedOffset(forGrowth delta: CGFloat, now: Date = .now) -> CGFloat? {
        guard now < armedUntil, abs(delta) >= 0.5, let geometry else { return nil }
        return Self.clampedOffset(geometry.contentOffset.y + delta, in: geometry, grownBy: delta)
    }

    /// `compensatedOffset` as `ScrollPosition.scrollTo(y:)` takes it: that
    /// counts from the top of the content, a content offset from above the
    /// top inset.
    func scrollTarget(forGrowth delta: CGFloat, now: Date = .now) -> CGFloat? {
        guard let offset = compensatedOffset(forGrowth: delta, now: now), let geometry else { return nil }
        return offset + geometry.contentInsets.top
    }

    /// Keeps the target inside the scrollable range of the content as it
    /// will be once the panels have resized.
    static func clampedOffset(_ y: CGFloat, in geometry: ScrollGeometry, grownBy delta: CGFloat) -> CGFloat {
        let minY = -geometry.contentInsets.top
        let contentHeight = geometry.contentSize.height + delta
        let maxY = max(minY, contentHeight + geometry.contentInsets.bottom - geometry.containerSize.height)
        return min(max(y, minY), maxY)
    }
}
#endif
