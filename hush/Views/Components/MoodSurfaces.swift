import SwiftUI

extension EnvironmentValues {
    /// The mood a sheet borrows its colors from. Set it where the sheet is
    /// presented (or on the sheet itself); without one it's the brand's sage.
    @Entry var seascapeMood: SeascapeMood = .still
}

/// Background for sheets and settings: the mood's sky, flat, so a sheet over
/// the seascape reads as the same night (or day) without a second picture.
struct SheetBackdrop: View {
    @Environment(\.seascapeMood) private var mood
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SeascapePalette.palette(for: mood, isDark: colorScheme == .dark).skyTop.color
            .ignoresSafeArea()
            .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: mood)
    }
}

extension SeascapePalette {
    /// Resting fill for a card in this mood. Always darker (or paler) than
    /// `tideFill`, and both hold body text.
    nonisolated var cardFill: SeascapeRGB { isNight ? waves[2] : waves[3] }
    /// The water in a card: a sliver at rest, the whole card once its sound
    /// is in the mix.
    nonisolated var tideFill: SeascapeRGB { isNight ? waves[1] : waves[0] }

    private nonisolated var isNight: Bool { skyTop.luminance < 0.2 }
}

extension View {
    /// Row surface for lists and panels on a `SheetBackdrop`: a wash over the
    /// sky rather than a gray of its own.
    func moodPanel(radius: CGFloat = HushRadius.md) -> some View {
        background(MoodPanelFill(), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// The same surface as a plain view, for `listRowBackground`.
struct MoodPanelFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.62)
    }
}

/// List section title in the app's serif.
struct MoodSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(.title3, design: .serif).weight(.semibold))
            .foregroundStyle(HushPalette.textPrimary)
            .textCase(nil)
            // Already large; past this, short words start to hyphenate.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A category chip: a drop of its mood's water, full when it's the current
/// one. Selection also shows as an outline (and a checkmark where the chip is
/// a choice rather than a bookmark). Callers add `.isSelected`.
struct MoodChip: View {
    let title: String
    let icon: String
    let mood: SeascapeMood
    let isSelected: Bool
    var showsCheckmark = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = SeascapePalette.palette(for: mood, isDark: colorScheme == .dark)
        HStack(spacing: 6) {
            Image(systemName: showsCheckmark && isSelected ? "checkmark" : icon)
                .accessibilityHidden(true)
            Text(title)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(HushPalette.textPrimary)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background {
            ZStack {
                palette.cardFill.color
                TideShape(level: isSelected ? 1 : 0.2, phase: Double(title.count))
                    .fill(palette.tideFill.color)
            }
        }
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(HushPalette.textPrimary, lineWidth: 1.5).opacity(isSelected ? 0.8 : 0))
        .animation(reduceMotion ? nil : HushMotion.standard, value: isSelected)
    }
}

/// Water with a rolling surface, filled from the bottom to `level`.
struct TideShape: Shape {
    /// 0 = empty, 1 = full to the top edge, crest included.
    var level: Double
    /// Shifts the wave, so neighbors don't share one crest.
    var phase: Double = 0
    var amplitude: CGFloat = 3

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            // From just below the bottom edge to just above the top one, so
            // both ends are flat fills with no crest showing.
            let surface = rect.maxY + amplitude - (rect.height + amplitude * 2) * level
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            let steps = max(2, Int(rect.width / 6))
            for step in 0...steps {
                let t = Double(step) / Double(steps)
                let y = sin(t * .pi * 2.4 + phase) * amplitude
                path.addLine(to: CGPoint(x: rect.minX + rect.width * t, y: surface + y))
            }
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
