#if os(macOS)
import AppKit
import SwiftUI

/// The status item: the brand's moon and waves. Up in the sky while Hush
/// plays, half behind the water while it doesn't.
struct MacMenuBarLabel: View {
    let model: MacModel

    var body: some View {
        let isPlaying = model.player.isPlaying
        Image(nsImage: isPlaying ? MacMenuBarIcon.playing : MacMenuBarIcon.paused)
            .accessibilityLabel(isPlaying ? "Hush, playing" : "Hush, paused")
    }
}

enum MacMenuBarIcon {
    static let playing = make(isPlaying: true)
    static let paused = make(isPlaying: false)

    static let size = NSSize(width: 18, height: 18)

    private static func make(isPlaying: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.set()
            let radius: CGFloat = 5.6
            let center = NSPoint(x: 9, y: isPlaying ? 11.4 : 6.6)
            NSGraphicsContext.saveGraphicsState()
            // Only the part above the water, with a sliver of sky between.
            let sky = wave(at: 7.6, phase: 0)
            sky.line(to: NSPoint(x: 18, y: 18))
            sky.line(to: NSPoint(x: 0, y: 18))
            sky.close()
            sky.addClip()
            NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
            NSGraphicsContext.restoreGraphicsState()

            for path in [wave(at: 5.6, phase: 0), wave(at: 2.2, phase: 0)] {
                path.lineWidth = 1.5
                path.lineCapStyle = .round
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func wave(at y: CGFloat, phase: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        for step in 0...32 {
            let x = 1 + 16 * CGFloat(step) / 32
            let point = NSPoint(x: x, y: y + 0.8 * sin(x / 16 * 2 * .pi * 1.5 + phase))
            if step == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        return path
    }
}

/// The menu bar panel: the same sea in a small window.
struct MacMenuBarPanel: View {
    let model: MacModel

    static let width: CGFloat = 320
    private static let skyHeight: CGFloat = 122

    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var isVisible = false

    private var player: PlayerViewModel { model.player }
    private var timer: TimerState { player.timerState }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: Self.skyHeight, alignment: .bottom)

            VStack(spacing: 8) {
                ForEach(player.activeSources) { source in
                    MacPanelFader(player: player, source: source, tint: player.palette(for: colorScheme).faderTint)
                }
            }
            .padding(.top, 34)

            footer
                .padding(.top, 14)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .frame(width: Self.width)
        .background {
            GeometryReader { proxy in
                MixSeascape(
                    viewModel: player,
                    moonX: 0.78,
                    horizon: (Self.skyHeight + 6) / max(1, proxy.size.height),
                    moonRadius: 32 / max(1, min(proxy.size.width, proxy.size.height)),
                    isVisible: isVisible
                )
                // As in the main window: a change cut short never ends.
                .id(isVisible)
            }
            .ignoresSafeArea()
        }
        .hushAnimates(while: isVisible)
        .background(HushWindowVisibility(isVisible: $isVisible))
        .onAppear { model.openMainWindow = { openWindow(id: "main") } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Menu {
                ForEach(model.scenes.entries) { entry in
                    Toggle(entry.preset.name, isOn: Binding(
                        get: { player.currentPreset?.id == entry.id },
                        set: { _ in start(entry.preset) }
                    ))
                }
                Divider()
                Button("Random Mix") { hasCompletedOnboarding = true; player.randomMix() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(player.currentTitle)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .opacity(0.7)
                }
                .foregroundStyle(HushPalette.textPrimary)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .frame(maxWidth: 190, alignment: .leading)
            .accessibilityLabel("Scene")
            .accessibilityValue(player.currentTitle)

            HStack(spacing: 4) {
                MacPlayButton(player: player, diameter: 40)
                    .padding(.trailing, 4)
                Button { player.cyclePreset(forward: false) } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(MacDockIconButtonStyle())
                    .accessibilityLabel("Previous scene")
                Button { player.cyclePreset(forward: true) } label: { Image(systemName: "forward.end.fill") }
                    .buttonStyle(MacDockIconButtonStyle())
                    .accessibilityLabel("Next scene")
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 8)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Menu {
                if timer.isRunning {
                    Button("Stop Timer") { player.stopTimer() }
                    Divider()
                }
                ForEach(TimerDuration.allCases) { duration in
                    Button(duration.label) { player.startTimer(duration: duration.seconds) }
                }
            } label: {
                pill {
                    Label(timer.isRunning ? timer.displayTime : "Timer", systemImage: "timer")
                        .monospacedDigit()
                }
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Timer")
            .accessibilityValue(timer.isRunning ? TimerSpeech.remaining(timer.remainingSeconds) : "Off")

            Spacer(minLength: 0)

            Button { model.showMainWindow() } label: { pill { Text("Open Hush") } }
            Button { NSApplication.shared.terminate(nil) } label: { pill { Text("Quit") } }
                .accessibilityLabel("Quit Hush")
        }
        .buttonStyle(HushPressButtonStyle())
    }

    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .font(.subheadline.weight(.medium))
            .foregroundStyle(HushPalette.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .hushGlass(in: Capsule(), interactive: true)
            .contentShape(Capsule())
    }

    private func start(_ preset: Preset) {
        hasCompletedOnboarding = true
        model.play(preset)
    }
}

private struct MacPanelFader: View {
    let player: PlayerViewModel
    let source: SoundSource
    let tint: Color

    var body: some View {
        LevelFader(
            title: source.displayName,
            icon: source.displayIcon,
            level: Binding(
                get: { player.activeSources.first { $0.id == source.id }?.volume ?? source.volume },
                set: { player.updateVolume(for: source, volume: $0) }
            ),
            tint: tint,
            height: 38
        )
    }
}
#endif
