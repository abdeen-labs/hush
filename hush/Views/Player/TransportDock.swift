#if os(iOS)
import SwiftUI

/// Deep water under the dock, so what scrolls behind it goes quiet.
struct DockShade: View {
    let viewModel: PlayerViewModel
    /// In the split, the shade melts away past the pane instead of ending in
    /// an edge beside the scenes.
    var meltsTrailing = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let water = viewModel.palette(for: colorScheme).waves[3].color
        LinearGradient(
            stops: [
                .init(color: water.opacity(0), location: 0),
                .init(color: water.opacity(0.72), location: 0.55),
                .init(color: water.opacity(0.9), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        .animation(HushMotion.sea(reduceMotion: reduceMotion), value: water)
        .mask {
            HStack(spacing: 0) {
                Color.black
                if meltsTrailing {
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Self.melt)
                }
            }
        }
        .padding(.top, -28)
        .padding(.trailing, meltsTrailing ? -Self.melt / 2 : 0)
        // Sideways too: iPhone Duo keeps its status bar beside the content,
        // and the shade would end in a visible edge there.
        .ignoresSafeArea(edges: [.bottom, .horizontal])
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let melt: CGFloat = 96
}

/// The floating transport: Play/Pause, the neighboring scenes, the timer.
struct TransportDock: View {
    let viewModel: PlayerViewModel
    /// Called right before a skip swaps the mix.
    let onSkip: () -> Void
    let onOpenTimer: (_ choosingDuration: Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) private var scaledPlayHeight: CGFloat = 54

    private var playHeight: CGFloat { min(scaledPlayHeight, 84) }
    private var isEmpty: Bool { viewModel.activeSources.isEmpty }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Play keeps a full line; the smaller controls share the
                // next, capped so the bar never fills the screen.
                VStack(spacing: 6) {
                    playButton
                    HStack(spacing: 8) {
                        skipButton(forward: false)
                        timerChip.frame(maxWidth: .infinity)
                        skipButton(forward: true)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                .padding(8)
                .hushGlass(in: RoundedRectangle(cornerRadius: 36, style: .continuous))
            } else {
                ViewThatFits(in: .horizontal) {
                    row(showsSkip: true)
                    row(showsSkip: false)
                }
                .padding(7)
                .hushGlass(in: Capsule())
            }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 16)
    }

    private func row(showsSkip: Bool) -> some View {
        HStack(spacing: 4) {
            if showsSkip { skipButton(forward: false) }
            playButton
                .frame(minWidth: 124)
            if showsSkip { skipButton(forward: true) }
            timerChip
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var playButton: some View {
        Button {
            viewModel.togglePlayback()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                    .font(.body.weight(.bold))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                Text(viewModel.isPlaying ? "Pause" : "Play")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    // Fading, the two words read through each other.
                    .contentTransition(.identity)
            }
            .foregroundStyle(isEmpty ? HushPalette.textPrimary.opacity(0.6) : HushPalette.onAccent)
            .frame(maxWidth: .infinity)
            .frame(minHeight: playHeight)
            .background(isEmpty ? HushPalette.outlineStrong : HushPalette.accent, in: Capsule())
        }
        .buttonStyle(HushPrimaryButtonStyle())
        .disabled(isEmpty)
        .accessibilityLabel(viewModel.isPlaying ? "Pause" : "Play")
        .accessibilityHint(isEmpty ? "Add a sound or choose a scene first" : "")
    }

    private func skipButton(forward: Bool) -> some View {
        Button {
            onSkip()
            viewModel.cyclePreset(forward: forward)
        } label: {
            Image(systemName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(HushPalette.textPrimary)
                .frame(width: 44)
                .frame(minHeight: max(44, playHeight))
                .contentShape(Rectangle())
        }
        .buttonStyle(HushPressButtonStyle())
        .accessibilityLabel(forward ? "Next scene" : "Previous scene")
    }

    private var timerChip: some View {
        TimerChip(viewModel: viewModel, minHeight: playHeight, onOpenTimer: onOpenTimer)
    }
}
#endif
