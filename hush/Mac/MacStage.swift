#if os(macOS)
import SwiftUI

/// Where things sit on the water, for the space there is. Pure, for tests.
nonisolated struct MacStageLayout: Equatable {
    static let spacing: CGFloat = 10
    /// Transport and the air around it.
    static let dockHeight: CGFloat = 104
    /// Gap between the waterline and the first row, which the swell needs.
    static let shore: CGFloat = 30
    /// Room above the waterline for the title.
    static let titleHeight: CGFloat = 84

    var columns: Int
    /// Shorter in a small window, so a full mix still fits.
    var rowHeight: CGFloat
    var blockWidth: CGFloat
    /// Waterline, as a fraction of the height.
    var horizon: Double
    /// The rows don't fit above the transport, so they scroll.
    var scrolls: Bool

    /// - Parameters:
    ///   - size: the part of the window not covered by the sidebar or library.
    ///   - rows: layers, plus the Add Sound row when there's room for one.
    static func resolve(size: CGSize, topInset: CGFloat, rows: Int) -> MacStageLayout {
        let available = max(0, size.width - 64)
        let columns = available >= 620 && rows > 4 ? 2 : 1
        let lines = CGFloat((max(rows, 1) + columns - 1) / columns)
        let highest = topInset + titleHeight
        /// Where the waterline has to be for rows this tall to end above the
        /// transport.
        func fitting(_ rowHeight: CGFloat) -> CGFloat {
            size.height - dockHeight - shore - lines * rowHeight - (lines - 1) * spacing
        }
        let rowHeight: CGFloat = fitting(48) >= highest ? 48 : 40
        let room = fitting(rowHeight)
        // In a big window a short mix would float far above the transport,
        // so the sea level drops to meet it.
        let wanted = min(max(size.height * 0.46, room - 150), size.height * 0.58)
        let waterline = max(highest, min(wanted, room))
        return MacStageLayout(
            columns: columns,
            rowHeight: rowHeight,
            blockWidth: min(available, columns == 2 ? 880 : 620),
            horizon: size.height > 0 ? waterline / size.height : 0.46,
            scrolls: room < highest
        )
    }
}

/// The current mix: the living sea, the scene's name in the sky, a fader per
/// layer on the water, and the transport.
struct MacStage: View {
    @Bindable var model: MacModel
    var isVisible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var player: PlayerViewModel { model.player }
    private var showsAddRow: Bool { !model.isMixFull }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let full = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            let size = CGSize(width: proxy.size.width, height: full.height)
            let layout = MacStageLayout.resolve(
                size: size, topInset: insets.top, rows: player.activeSources.count + (showsAddRow ? 1 : 0)
            )
            let waterline = full.height * layout.horizon
            let edge = (size.width - layout.blockWidth) / 2
            // The moon stays over the right end of the rows, whatever is
            // open beside them.
            let moonX = insets.leading + edge + layout.blockWidth * 0.8
            let moonRadius = min(0.145, 0.1 * full.width / max(1, min(full.width, full.height)))
            let moonEdge = moonX - insets.leading - moonRadius * min(full.width, full.height)

            VStack(spacing: 0) {
                title
                    .frame(maxWidth: max(200, moonEdge - edge - 24), maxHeight: .infinity, alignment: .bottomLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 22)
                    .frame(height: max(0, waterline - insets.top))

                rows(layout)
                    .padding(.top, MacStageLayout.shore)

                Spacer(minLength: 0)
            }
            .frame(width: layout.blockWidth)
            .frame(width: proxy.size.width, height: proxy.size.height)
            // Adding a layer may move the sea; resizing the window must not
            // animate, or everything trails behind its edge.
            .animation(reduceMotion ? nil : HushMotion.slow, value: player.activeSources.count)
            .background {
                MixSeascape(
                    viewModel: player,
                    moonX: full.width > 0 ? moonX / full.width : 0.7,
                    horizon: layout.horizon,
                    moonRadius: moonRadius,
                    isVisible: isVisible
                )
                // The rows' animation, so the waterline moves with them.
                .animation(reduceMotion ? nil : HushMotion.slow, value: player.activeSources.count)
                .transaction(value: full) { $0.disablesAnimations = true }
                // A new sea each time the window goes or comes back: one
                // hidden halfway through a change would never finish it.
                .id(isVisible)
                .ignoresSafeArea()
            }
            .overlay(alignment: .bottom) {
                MacTransport(model: model)
                    .padding(.bottom, 22)
            }
            // The corner of the sky is the one place no mix ever reaches.
            .overlay(alignment: .topTrailing) {
                ZStack { noticeBar }
                    .animation(HushMotion.standard, value: model.notice?.id)
                    .padding(.trailing, 14)
            }
            .overlay(alignment: .top) { banner }
        }
    }

    // MARK: - Title

    private var title: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(player.currentTitle)
                .font(.system(size: 46, weight: .semibold, design: .serif))
                .foregroundStyle(HushPalette.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .id(player.currentTitle)
                .transition(.hushSwap)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)

            if player.updatableScene != nil, !model.needsNewScene {
                Menu {
                    Button("Save Changes") { model.save() }
                    Button("Save as New Scene\u{2026}") { model.saveAsNewScene() }
                    Divider()
                    Button("Discard Changes") { model.discardChanges() }
                } label: {
                    MacPillLabel(icon: "pencil", text: "Edited")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .transition(.opacity)
            } else if model.needsNewScene {
                Button { model.saveAsNewScene() } label: {
                    MacPillLabel(icon: "square.and.arrow.down", text: "Save Scene")
                }
                .buttonStyle(HushPressButtonStyle())
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : HushMotion.slow, value: player.currentTitle)
        .animation(reduceMotion ? nil : HushMotion.standard, value: player.updatableScene?.id)
    }

    // MARK: - Layers

    @ViewBuilder
    private func rows(_ layout: MacStageLayout) -> some View {
        if layout.scrolls {
            ScrollView {
                grid(layout)
            }
            .scrollIndicators(.never)
            .padding(.bottom, MacStageLayout.dockHeight - 8)
        } else {
            grid(layout)
        }
    }

    private func grid(_ layout: MacStageLayout) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: MacStageLayout.spacing), count: layout.columns),
            spacing: MacStageLayout.spacing
        ) {
            ForEach(player.activeSources) { source in
                MacLayerRow(model: model, source: source, tint: player.palette(for: colorScheme).faderTint, height: layout.rowHeight)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
            }
            if showsAddRow {
                addRow(height: layout.rowHeight)
            }
        }
        .id(player.mixGeneration)
        .transition(.hushSwap)
    }

    private func addRow(height: CGFloat) -> some View {
        Button {
            model.searchSounds()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 24)
                Text("Add Sound")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(HushPalette.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: height)
            .hushGlass(in: RoundedRectangle(cornerRadius: height / 2, style: .continuous), interactive: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(HushPressButtonStyle())
    }

    // MARK: - Messages

    @ViewBuilder
    private var banner: some View {
        if let warning = player.activeWarning {
            HushBanner(icon: warning.icon, title: warning.title, message: warning.message, accent: warning.accent) {
                player.dismissWarning()
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var noticeBar: some View {
        if let notice = model.notice {
            HStack(spacing: 10) {
                Image(systemName: notice.icon)
                    .foregroundStyle(HushPalette.textSecondary)
                    .accessibilityHidden(true)
                Text(notice.message)
                    .foregroundStyle(HushPalette.textPrimary)
                if let undo = notice.undo {
                    Button("Undo") {
                        model.notice = nil
                        undo()
                    }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(HushPalette.accentSoft)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .hushGlass(in: Capsule())
            .transition(.opacity)
            .task(id: notice.id) {
                // The message goes; Undo stays in the Edit menu.
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                withAnimation(HushMotion.slow) { model.notice = nil }
            }
        }
    }
}

/// A small glass label for the pills under the title.
struct MacPillLabel: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            Text(text)
                .font(.subheadline.weight(.medium))
        }
        .foregroundStyle(HushPalette.textPrimary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .hushGlass(in: Capsule(), interactive: true)
        .contentShape(Capsule())
    }
}
#endif
