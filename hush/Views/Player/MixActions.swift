#if os(iOS)
import SwiftUI

/// What you can do to the mix as a whole: add to it, keep it, let it drift.
struct MixActions: View {
    @Bindable var viewModel: PlayerViewModel
    let onAdd: () -> Void
    let onSaveNew: () -> Void
    let onUpdate: () -> Void

    private var layerCount: Int { viewModel.activeSources.count }
    private var isFull: Bool { layerCount >= AudioConstants.maxSimultaneousSources }

    var body: some View {
        CenteredFlow(spacing: 8) {
            if isFull {
                fullPill
            } else {
                Button(action: onAdd) { PillLabel(icon: "plus", text: "Add Sound") }
            }
            if layerCount > 0 {
                savePill
                driftPill
            }
        }
        .buttonStyle(HushPressButtonStyle())
    }

    /// At the cap: say so instead of silently hiding the add button.
    private var fullPill: some View {
        PillLabel(icon: "checkmark", text: "\(layerCount) of \(AudioConstants.maxSimultaneousSources)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mix is full. \(layerCount) of \(AudioConstants.maxSimultaneousSources) sounds.")
    }

    @ViewBuilder
    private var savePill: some View {
        if let scene = viewModel.updatableScene {
            // A tweaked scene is loaded: offer to write the tweaks back to
            // it, or branch off a new one.
            Menu {
                Button(action: onUpdate) {
                    Label("Update \u{201C}\(scene.name)\u{201D}", systemImage: "arrow.triangle.2.circlepath")
                }
                Button(action: onSaveNew) {
                    Label("Save as New Scene…", systemImage: "plus.square.on.square")
                }
                SceneShareLink(currentMixOf: viewModel)
            } label: {
                PillLabel(icon: "square.and.arrow.down", text: "Update")
            }
        } else {
            Button(action: onSaveNew) {
                PillLabel(icon: "square.and.arrow.down", text: "Save")
            }
            .accessibilityLabel("Save as a scene")
            .accessibilityInputLabels(["Save", "Save as a scene"])
        }
    }

    private var driftPill: some View {
        Button {
            viewModel.isDriftEnabled.toggle()
        } label: {
            PillLabel(icon: "water.waves", text: "Drift", isOn: viewModel.isDriftEnabled)
        }
        .accessibilityRepresentation {
            Toggle("Drift", isOn: $viewModel.isDriftEnabled)
                .accessibilityHint("Lets each sound's level wander slowly")
        }
        .sensoryFeedback(.selection, trigger: viewModel.isDriftEnabled)
    }
}

private struct PillLabel: View {
    let icon: String
    let text: String
    /// Filled rather than tinted, so "on" doesn't rest on a hue.
    var isOn = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.footnote.weight(.bold))
            Text(text)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isOn ? HushPalette.onAccent : HushPalette.textPrimary)
        .contentTransition(.identity)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .background { Capsule().fill(HushPalette.accent).opacity(isOn ? 1 : 0) }
        .animation(HushMotion.quick, value: isOn)
        .hushGlass(in: Capsule(), interactive: true)
        .contentShape(Capsule())
    }
}

/// Lays children out in centered rows, wrapping when they don't fit.
struct CenteredFlow: Layout {
    var spacing: CGFloat = 8

    /// Which children share each row, for the width given.
    nonisolated static func rows(widths: [CGFloat], available: CGFloat, spacing: CGFloat) -> [Range<Int>] {
        var rows: [Range<Int>] = []
        var start = 0
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            let needed = index == start ? width : used + spacing + width
            if index > start, needed > available {
                rows.append(start..<index)
                start = index
                used = width
            } else {
                used = needed
            }
        }
        if start < widths.count { rows.append(start..<widths.count) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let available = proposal.width ?? .infinity
        let sizes = subviews.map { $0.sizeThatFits(.init(width: available, height: nil)) }
        let rows = Self.rows(widths: sizes.map(\.width), available: available, spacing: spacing)
        let height = rows.reduce(0) { $0 + (sizes[$1].map(\.height).max() ?? 0) }
            + spacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map { row in sizes[row].reduce(0) { $0 + $1.width } + spacing * CGFloat(row.count - 1) }.max()
        return CGSize(width: proposal.width ?? widest ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.init(width: bounds.width, height: nil)) }
        var y = bounds.minY
        for row in Self.rows(widths: sizes.map(\.width), available: bounds.width, spacing: spacing) {
            let width = sizes[row].reduce(0) { $0 + $1.width } + spacing * CGFloat(row.count - 1)
            let height = sizes[row].map(\.height).max() ?? 0
            var x = bounds.midX - width / 2
            for index in row {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + height / 2), anchor: .leading,
                    proposal: ProposedViewSize(sizes[index])
                )
                x += sizes[index].width + spacing
            }
            y += height + spacing
        }
    }
}
#endif
