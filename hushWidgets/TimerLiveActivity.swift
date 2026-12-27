import ActivityKit
import SwiftUI
import WidgetKit

struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            TimerLockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(context.state.palette(isDark: true).skyTop.color)
                .activitySystemActionForegroundColor(TimerActivityInk.rgb(isDark: true).color)
        } dynamicIsland: { context in
            let state = context.state
            let ink = TimerActivityInk.rgb(isDark: true).color
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading, priority: 1) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(state.sceneName)
                            .font(.system(.subheadline, design: .serif, weight: .semibold))
                            .lineLimit(1)
                        TimerCountdown(state: state, isStale: context.isStale)
                            .font(.system(size: 30, weight: .light))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .foregroundStyle(ink)
                    .padding(.leading, 6)
                    .accessibilityElement(children: .combine)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerActivityButtons(state: state, isStale: context.isStale, ink: ink)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimerActivitySea(state: state, isStale: context.isStale)
                        .frame(height: 62)
                        .padding(.top, 6)
                }
            } compactLeading: {
                TimerActivityPorthole(state: state, isStale: context.isStale)
                    .frame(width: 23, height: 23)
            } compactTrailing: {
                TimerCountdown(state: state, isStale: context.isStale)
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(state.palette(isDark: true).moon.color)
                    // A timer text asks for all the width there is.
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: state.interval.upperBound.timeIntervalSince(state.start) > 3600 ? 56 : 42)
            } minimal: {
                TimerActivityPorthole(state: state, isStale: context.isStale)
            }
            .keylineTint(state.palette(isDark: true).moon.color)
        }
    }
}
