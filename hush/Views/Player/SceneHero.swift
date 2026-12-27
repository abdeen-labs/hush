#if os(iOS)
import SwiftUI

/// The open part of the first screen: sky for the moon (and a running
/// timer's countdown), then the scene's name on the first wave.
struct SceneHero: View {
    let viewModel: PlayerViewModel
    let composition: PlayerComposition
    let scroll: PlayerScroll
    /// Safe area plus anything else above the scroll content.
    let topInset: CGFloat
    /// The name fits on the first wave and is written in its ink. Off at
    /// accessibility sizes, where it runs over several waves.
    let isTitleOnWave: Bool
    var showsCountdown = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var titleColor: Color {
        // Once scrolled, the name leaves its wave for the sky.
        guard isTitleOnWave, scroll.depth < 0.25 else { return HushPalette.textPrimary }
        let isDark = colorScheme == .dark
        return viewModel.palette(for: colorScheme).inkOnFirstWave(isDark: isDark).color
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: max(12, composition.titleTop - topInset))
                .overlay(alignment: .top) {
                    if showsCountdown, viewModel.timerState.isRunning {
                        countdown.transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : HushMotion.slow, value: viewModel.timerState.isRunning)

            SceneTitle(text: viewModel.currentTitle, isFitted: isTitleOnWave, scale: composition.titleScale)
                .foregroundStyle(titleColor)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: titleColor)
                .id(viewModel.currentTitle)
                .transition(.hushSwap)
                .frame(maxWidth: .infinity)
                .frame(minHeight: composition.titleHeight)
                .frame(height: isTitleOnWave ? composition.titleHeight : nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(viewModel.currentTitle)
                .accessibilityValue(viewModel.isCurrentPresetModified ? "Edited" : "")
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var countdown: some View {
        Text(viewModel.timerState.displayTime)
            .font(.system(size: 46, weight: .medium, design: .serif))
            .monospacedDigit()
            .foregroundStyle(HushPalette.textPrimary)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
            .animation(reduceMotion ? nil : HushMotion.standard, value: viewModel.timerState.displayTime)
            .frame(height: PlayerComposition.countdownHeight - 4)
            // The transport's timer chip speaks for it.
            .accessibilityHidden(true)
    }
}

/// The scene's name: one large line, or two smaller ones when it's long.
private struct SceneTitle: View {
    let text: String
    let isFitted: Bool
    let scale: CGFloat

    @ScaledMetric(relativeTo: .largeTitle) private var large: CGFloat = 42
    @ScaledMetric(relativeTo: .largeTitle) private var medium: CGFloat = 34
    @ScaledMetric(relativeTo: .largeTitle) private var small: CGFloat = 27

    var body: some View {
        Group {
            if isFitted {
                ViewThatFits(in: .horizontal) {
                    line(large)
                    line(medium)
                    Text(text)
                        .font(font(small))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
            } else {
                Text(text)
                    .font(font(medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func line(_ size: CGFloat) -> some View {
        Text(text).font(font(size)).lineLimit(1).fixedSize()
    }

    private func font(_ size: CGFloat) -> Font {
        .system(size: size * scale, weight: .semibold, design: .serif)
    }
}
#endif
