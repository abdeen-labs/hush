#if os(iOS)
import ActivityKit
import Foundation

/// The running timer, as the Lock Screen and Dynamic Island show it.
nonisolated struct TimerActivityAttributes: ActivityAttributes {
    /// Everything can change mid-timer (another scene, a pause), so nothing
    /// is a fixed attribute.
    struct ContentState: Codable, Hashable, Sendable {
        var sceneName: String
        var mood: SeascapeMood
        var start: Date
        var end: Date
        var isPlaying: Bool
        /// `SeascapeState.altitude`, in coarse steps.
        var altitude: Double

        /// What the system's countdown runs over. Never inverted, which traps.
        var interval: ClosedRange<Date> { min(start, end)...end }
    }
}

nonisolated extension SeascapeMood: Codable {}
#endif
