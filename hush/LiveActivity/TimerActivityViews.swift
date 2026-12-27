#if os(iOS)
import AppIntents
import SwiftUI

// The Live Activity's views. Compiled into the widget extension, which shows
// them, and into the app, whose tests render them.

typealias TimerActivityState = TimerActivityAttributes.ContentState

extension TimerActivityState {
    func palette(isDark: Bool) -> SeascapePalette { .palette(for: mood, isDark: isDark) }
}

/// Text and glyph color over the sky.
nonisolated enum TimerActivityInk {
    static func rgb(isDark: Bool) -> SeascapeRGB {
        isDark ? SeascapeRGB(0xF5F3EC) : SeascapeRGB(0x1C1A16)
    }
}

// MARK: - Lock Screen

struct TimerLockScreenView: View {
    let state: TimerActivityState
    /// The timer ran out while Hush was asleep and couldn't say so.
    var isStale = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// The always-on display is always night.
    private var isDark: Bool { colorScheme == .dark || isLuminanceReduced }

    var body: some View {
        let palette = state.palette(isDark: isDark)
        let ink = TimerActivityInk.rgb(isDark: isDark).color

        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(state.sceneName)
                    .font(.system(.headline, design: .serif, weight: .semibold))
                    .lineLimit(1)
                TimerCountdown(state: state, isStale: isStale)
                    .font(.system(size: 38, weight: .light))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            TimerActivityButtons(state: state, isStale: isStale, ink: ink)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 58)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background {
            SeascapeSketch(
                palette: palette, isDark: isDark,
                altitude: isStale ? -1 : state.altitude,
                moonX: 0.56, horizon: 0.66, moonRadius: 0.17, swell: 0.03
            )
        }
    }
}

/// Counts down on its own; the app sends nothing for it.
struct TimerCountdown: View {
    let state: TimerActivityState
    var isStale = false

    var body: some View {
        if isStale {
            Text("Done")
        } else {
            Text(timerInterval: state.interval, countsDown: true)
                .monospacedDigit()
        }
    }
}

struct TimerActivityButtons: View {
    let state: TimerActivityState
    var isStale = false
    let ink: Color
    var size: CGFloat = 44

    var body: some View {
        HStack(spacing: 10) {
            if !isStale {
                Button(intent: PlayPauseIntent()) {
                    glyph(state.isPlaying ? "pause.fill" : "play.fill")
                }
                .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
            }
            Button(intent: CancelTimerIntent()) {
                glyph("xmark")
            }
            .accessibilityLabel(isStale ? "Dismiss" : "Cancel timer")
        }
        .buttonStyle(.plain)
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(ink.opacity(0.14), in: Circle())
            .contentShape(Circle())
    }
}

// MARK: - Dynamic Island

/// The compact and minimal glyph: the moon over the water, in a porthole.
struct TimerActivityPorthole: View {
    let state: TimerActivityState
    var isStale = false

    var body: some View {
        SeascapeSketch(
            palette: state.palette(isDark: true), isDark: true,
            altitude: isStale ? -1 : state.altitude,
            horizon: 0.6, moonRadius: 0.21, swell: 0.035, headroom: 0.08
        )
        .clipShape(Circle())
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The expanded island's strip of sea.
struct TimerActivitySea: View {
    let state: TimerActivityState
    var isStale = false

    var body: some View {
        SeascapeSketch(
            palette: state.palette(isDark: true), isDark: true,
            altitude: isStale ? -1 : state.altitude,
            horizon: 0.56, moonRadius: 0.19, swell: 0.035, headroom: 0.08
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
#endif
