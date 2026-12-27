#if os(macOS)
import SwiftUI

/// One layer: its fader, its settings, and a way out.
///
/// With the keyboard: Tab to the row, arrows for the level (Option for fine
/// steps), Delete to remove.
struct MacLayerRow: View {
    let model: MacModel
    let source: SoundSource
    let tint: Color
    var height: CGFloat = 48

    @State private var isHovering = false
    @State private var showsSettings = false
    @FocusState private var isFocused: Bool
    /// The ring is for people steering with the keyboard; a click or the
    /// window opening shouldn't draw one.
    @State private var showsFocusRing = false

    private var player: PlayerViewModel { model.player }
    private var missing: UserSoundAsset? { model.missingImport(for: source) }

    private var level: Binding<Float> {
        Binding(
            get: { player.activeSources.first { $0.id == source.id }?.volume ?? source.volume },
            set: { player.updateVolume(for: source, volume: $0) }
        )
    }

    var body: some View {
        LevelFader(
            title: missing?.displayName ?? source.displayName,
            icon: missing == nil ? source.displayIcon : "exclamationmark.triangle.fill",
            level: level,
            tint: missing == nil ? tint : HushPalette.danger,
            height: height,
            trailingInset: trailingInset,
            motion: source.effectiveMotion
        )
        .focusable(interactions: .edit)
        .focused($isFocused)
        .focusEffectDisabled()
        .overlay {
            if isFocused, showsFocusRing {
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .inset(by: -2)
                    .strokeBorder(HushPalette.textPrimary.opacity(0.8), lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: isFocused) { _, focused in
            showsFocusRing = focused && NSApplication.shared.currentEvent?.type == .keyDown
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .delete, .deleteForward, .space], phases: [.down, .repeat], action: handleKey)
        .overlay(alignment: .trailing) { controls }
        .onHover { isHovering = $0 }
        .contextMenu {
            if let missing { Button("Relink File\u{2026}") { model.relink(missing) } }
            else { Button("Sound Settings\u{2026}") { showsSettings = true } }
            Button("Remove") { player.removeSource(source) }
        }
        .accessibilityElement(children: .contain)
    }

    private var trailingInset: CGFloat {
        missing == nil ? 72 : 112
    }

    private var showsControls: Bool {
        isHovering || (isFocused && showsFocusRing) || showsSettings
    }

    private var controls: some View {
        HStack(spacing: 0) {
            if let missing {
                Button("Relink") { model.relink(missing) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .frame(height: 32)
                    .padding(.horizontal, 6)
                    .accessibilityLabel("Relink \(missing.displayName)")
            } else {
                Button { showsSettings.toggle() } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 28, height: 32)
                        .contentShape(Rectangle())
                }
                .help(source.subtitle)
                .accessibilityLabel("\(source.displayName) settings")
                .popover(isPresented: $showsSettings, arrowEdge: .bottom) {
                    MacLayerSettings(player: player, source: source)
                }
            }
            Button { player.removeSource(source) } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .help("Remove")
            .accessibilityLabel("Remove \(source.displayName)")
        }
        .buttonStyle(HushPressButtonStyle())
        .foregroundStyle(HushPalette.textPrimary)
        .opacity(showsControls ? 1 : 0.6)
        .animation(HushMotion.quick, value: showsControls)
        .padding(.trailing, 8)
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        showsFocusRing = true
        let step: Float = press.modifiers.contains(.option) ? 0.01 : 0.05
        switch press.key {
        case .leftArrow: level.wrappedValue = max(0, level.wrappedValue - step)
        case .rightArrow: level.wrappedValue = min(1, level.wrappedValue + step)
        case .space where press.phase == .down: player.togglePlayback()
        case .delete, .deleteForward: player.removeSource(source)
        default: return .ignored
        }
        return .handled
    }
}

/// What shapes the layer (its tone, beat, masking strength or character) and
/// how it moves.
struct MacLayerSettings: View {
    let player: PlayerViewModel
    let source: SoundSource

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(source.displayName)
                .font(.headline)

            switch source.type {
            case .pureTone, .drone:
                chips(TonePreset.allCases, label: \.label,
                      isSelected: { $0.frequency == (source.toneFrequency ?? TonePreset.hz432.frequency) }) {
                    player.updateToneFrequency(for: source, frequency: $0.frequency)
                }
            case .binauralBeats, .isochronicTones, .monauralBeats:
                chips(BinauralRange.allCases, label: \.rawValue, isSelected: { $0 == source.binauralRange }) {
                    player.updateBinaural(for: source, range: $0, frequency: $0.defaultFrequency)
                }
                Text(source.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .speechMasking:
                MaskingStrengthSlider(strength: Binding(
                    get: { source.maskingStrength ?? 0.5 },
                    set: { player.updateMaskingStrength(for: source, strength: $0) }
                ))
            default:
                if let control = source.type.characterControl {
                    CharacterSlider(control: control, value: Binding(
                        get: { source.character ?? CharacterControl.defaultValue },
                        set: { player.updateCharacter(for: source, value: $0) }
                    ))
                }
            }

            if source.type.supportsMotion {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Motion")
                        .font(.caption)
                        .foregroundStyle(HushPalette.textSecondary)
                        .accessibilityHidden(true)
                    chips(LayerMotion.allCases, columns: 3, label: \.label, isSelected: { $0 == source.effectiveMotion }) {
                        player.updateMotion(for: source, value: $0)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Motion")
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func chips<Option: Identifiable>(
        _ options: [Option], columns: Int = 4, label: KeyPath<Option, String>,
        isSelected: @escaping (Option) -> Bool, select: @escaping (Option) -> Void
    ) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
            ForEach(options) { option in
                MacChoiceChip(text: option[keyPath: label], isSelected: isSelected(option)) { select(option) }
            }
        }
    }
}

/// A pointer-sized choice in a grid. Selection shows by fill and outline.
struct MacChoiceChip: View {
    let text: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(isSelected ? AnyShapeStyle(HushPalette.chipActive) : AnyShapeStyle(.primary.opacity(0.07)), in: shape)
                .overlay(shape.strokeBorder(isSelected ? HushPalette.accentSoft : .clear, lineWidth: 1))
                .overlay(shape.fill(HushPalette.textPrimary.opacity(isHovering && !isSelected ? 0.06 : 0)))
                .animation(HushMotion.quick, value: isHovering)
                .animation(HushMotion.quick, value: isSelected)
                .contentShape(shape)
        }
        .buttonStyle(HushPressButtonStyle())
        .onHover { isHovering = $0 }
        .foregroundStyle(HushPalette.textPrimary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 9, style: .continuous) }
}
#endif
