#if os(iOS)
import SwiftUI

/// Column math for the poster grid.
nonisolated enum SceneGridLayout {
    static let spacing: CGFloat = 12
    /// Two on any phone; past that, a column per poster that keeps its shape.
    private static let posterWidth: CGFloat = 176

    static func columnCount(width: CGFloat, isAccessibilitySize: Bool) -> Int {
        if isAccessibilitySize { return width >= 700 ? 2 : 1 }
        return max(2, Int((width + spacing) / (posterWidth + spacing)))
    }

    static func cardHeight(width: CGFloat, columns: Int, isAccessibilitySize: Bool) -> CGFloat {
        guard width > 0, columns > 0 else { return 200 }
        let column = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        return (column * (isAccessibilitySize ? 0.72 : 1.22)).rounded()
    }
}

/// A scene as a small poster: its own sea, its name, what's in it.
struct SceneCard: View {
    let preset: Preset
    let summary: String
    let isSelected: Bool
    let isPlaying: Bool
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let mood = SeascapeState.mood(for: preset.sources)
        ScenePoster(
            title: preset.name,
            detail: summary,
            height: height,
            deepWater: SeascapePalette.palette(for: mood, isDark: colorScheme == .dark).waves[3].color,
            isSelected: isSelected
        ) {
            SceneArt(sources: preset.sources, id: preset.id, moonX: 0.68, horizon: 0.42)
        } badge: {
            if isSelected {
                NowPlayingBadge(isPlaying: isPlaying)
            } else {
                Image(systemName: preset.icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary.opacity(0.85))
                    .padding(.leading, 4)
            }
        }
    }
}

/// Random Mix: a sea borrowed from four moods at once.
struct RandomMixCard: View {
    let height: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    /// One wave from each of four moods, back to front.
    static func state(isDark: Bool) -> SeascapeState {
        func palette(_ mood: SeascapeMood) -> SeascapePalette { .palette(for: mood, isDark: isDark) }
        var mixed = palette(.dusk)
        mixed.waves = [palette(.ember).waves[0], palette(.dusk).waves[0], palette(.ocean).waves[1], palette(.aurora).waves[2]]
        var state = SeascapeState(palette: mixed)
        state.altitude = 0.55
        state.swell = 0.75
        state.stars = isDark ? 1 : 0
        state.daylight = isDark ? 0 : 1
        state.moonX = 0.68
        state.horizon = 0.42
        return state
    }

    var body: some View {
        let state = Self.state(isDark: colorScheme == .dark)
        ScenePoster(
            title: "Random Mix",
            detail: "Shuffle a few sounds",
            height: height,
            deepWater: state.palette.waves[3].color,
            isSelected: false
        ) {
            SeascapeView(state: state, isAnimating: false, phase: 40)
        } badge: {
            Image(systemName: "dice.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(HushPalette.textPrimary.opacity(0.85))
                .padding(.leading, 4)
        }
    }
}

private struct ScenePoster<Art: View, Badge: View>: View {
    let title: String
    let detail: String
    let height: CGFloat
    let deepWater: Color
    let isSelected: Bool
    @ViewBuilder let art: Art
    @ViewBuilder let badge: Badge

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous)
    }

    private var shade: Double { dynamicTypeSize > .xLarge ? 0.7 : 0.3 }

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 3) {
            badge
                .frame(minHeight: 28, alignment: .leading)
            Spacer(minLength: isLarge ? 60 : 8)
            Text(title)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .lineLimit(isLarge ? nil : 2)
                .minimumScaleFactor(isLarge ? 1 : 0.85)
            Text(detail)
                .font(.caption.weight(.medium))
                .opacity(0.86)
                .lineLimit(isLarge ? nil : 2)
        }
        .foregroundStyle(HushPalette.textPrimary)
        .multilineTextAlignment(.leading)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: isLarge ? nil : height, alignment: .leading)
        .background {
            art.overlay {
                // Deeper water under the words, and higher up the poster when
                // larger text needs it.
                LinearGradient(
                    stops: [
                        .init(color: deepWater.opacity(0), location: isLarge ? 0.18 : 0.38),
                        .init(color: deepWater.opacity(isLarge ? 0.8 : shade), location: isLarge ? 0.5 : 0.6),
                        .init(color: deepWater.opacity(0.85), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(HushPalette.outline, lineWidth: 1)
            if isSelected {
                shape.strokeBorder(HushPalette.textPrimary, lineWidth: 2.5)
                    .transition(.opacity)
            }
        }
        .contentShape(shape)
    }
}

/// Marks the loaded scene in words and a symbol, not just a ring.
private struct NowPlayingBadge: View {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isPlaying ? "waveform" : "pause.fill")
                .font(.caption2.weight(.bold))
                .symbolEffect(.variableColor.iterative, isActive: isPlaying && !reduceMotion)
            Text(isPlaying ? "Playing" : "Paused")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(HushPalette.onAccent)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(HushPalette.accent, in: Capsule())
    }
}

/// Posters sink a little under the finger.
struct SceneCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(HushMotion.quick, value: configuration.isPressed)
    }
}
#endif
