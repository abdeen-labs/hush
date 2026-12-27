#if os(iOS)
import Accessibility
import SwiftUI
import UniformTypeIdentifiers

/// The mix: one fader per layer, floating on the water.
struct MixLayers: View {
    let viewModel: PlayerViewModel

    var body: some View {
        if viewModel.activeSources.isEmpty {
            Text("Pick a scene below, or add a sound.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(HushPalette.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .transition(.opacity)
        } else {
            VStack(spacing: 8) {
                ForEach(viewModel.activeSources) { source in
                    LayerRow(source: source, viewModel: viewModel)
                        .transition(.opacity)
                }
            }
            // A new mix is a new stack: the old rows leave at once and the
            // new ones fade in, never both on screen.
            .id(viewModel.mixGeneration)
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
        }
    }
}

/// One layer: its level, a remove button, and (for sounds with settings and
/// missing files) controls that unfold underneath.
private struct LayerRow: View {
    let source: SoundSource
    let viewModel: PlayerViewModel

    @Environment(UserSoundLibrary.self) private var library
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var volume: Float
    @State private var maskingStrength: Float
    @State private var character: Float
    @State private var isExpanded = false
    @State private var showRelinkPicker = false
    @State private var relinkError: String?

    private static let buttonSize: CGFloat = 44

    init(source: SoundSource, viewModel: PlayerViewModel) {
        self.source = source
        self.viewModel = viewModel
        _volume = State(initialValue: source.volume)
        _maskingStrength = State(initialValue: source.maskingStrength ?? 0.5)
        _character = State(initialValue: source.character ?? CharacterControl.defaultValue)
    }

    /// The backing user asset, when its file is missing.
    private var missingUserAsset: UserSoundAsset? {
        guard let id = source.assetID,
              let uuid = UserSoundAsset.uuid(fromAssetID: id),
              let record = library.assetsByID[uuid],
              record.isMissing else { return nil }
        return record
    }

    private var controls: LayerControls { LayerControls(source.type) }

    var body: some View {
        let missing = missingUserAsset

        VStack(spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                stackedFader(isMissing: missing != nil)
            } else {
                fader(title: source.displayName, isMissing: missing != nil)
                    .overlay(alignment: .trailing) { buttons.padding(.trailing, 4) }
            }

            if let missing {
                panel { relinkControls(missing) }
            } else if isExpanded {
                panel { settings }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -10)))
            }
        }
        .accessibilityElement(children: .contain)
        .onChange(of: volume) {
            // Skip the echo of a sync from the view model below.
            guard volume != source.volume else { return }
            viewModel.updateVolume(for: source, volume: volume)
        }
        // The local @State keeps dragging smooth, but it only seeds once per
        // row identity. Presets reuse source UUIDs, so reloading one keeps
        // this row alive with a new level: follow the view model's value.
        .onChange(of: source.volume) { _, newValue in
            if volume != newValue { volume = newValue }
        }
        .onChange(of: source.maskingStrength) { _, newValue in
            let strength = newValue ?? 0.5
            if maskingStrength != strength { maskingStrength = strength }
        }
        .onChange(of: source.character) { _, newValue in
            let value = newValue ?? CharacterControl.defaultValue
            if character != value { character = value }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isExpanded)
        .fileImporter(
            isPresented: $showRelinkPicker,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false,
            onCompletion: relink
        )
    }

    // MARK: Fader

    private func fader(title: String, isMissing: Bool) -> some View {
        LevelFader(
            title: title,
            icon: isMissing ? "exclamationmark.triangle.fill" : source.displayIcon,
            level: $volume,
            tint: viewModel.palette(for: colorScheme).faderTint,
            trailingInset: dynamicTypeSize.isAccessibilitySize ? 0 : (isMissing ? 1 : 2) * Self.buttonSize + 6
        )
        // Level first, then the buttons drawn over it.
        .accessibilitySortPriority(1)
    }

    /// Accessibility sizes: the name gets its own full-width line, since a
    /// fader can't wrap one that large around its buttons.
    private func stackedFader(isMissing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Text(source.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: Self.buttonSize, alignment: .leading)
                    // The fader carries the name; one stop, not two.
                    .accessibilityHidden(true)
                buttons
            }
            fader(title: "", isMissing: isMissing)
                .accessibilityLabel(source.displayName)
        }
        .padding(.bottom, 10)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            if missingUserAsset == nil {
                Button(action: toggleExpanded) {
                    glyph("chevron.down")
                        .rotationEffect(.degrees(isExpanded ? -180 : 0))
                }
                .accessibilityLabel("\(source.displayName) settings")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            }
            Button {
                viewModel.removeSource(source)
            } label: {
                glyph("xmark")
            }
            .accessibilityLabel("Remove \(source.displayName)")
        }
        .buttonStyle(HushPressButtonStyle())
    }

    private func glyph(_ name: String) -> some View {
        Image(systemName: name)
            .font(.footnote.weight(.bold))
            // The target is already 44pt; past this the glyph only crowds it.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .foregroundStyle(HushPalette.textPrimary.opacity(0.8))
            .frame(width: Self.buttonSize, height: Self.buttonSize)
            .contentShape(Rectangle())
    }

    private func toggleExpanded() {
        withAnimation(reduceMotion ? nil : HushMotion.standard) { isExpanded.toggle() }
    }

    // MARK: Unfolded controls

    private func panel(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            // Chip rows run edge to edge, so a cut-off chip says "scroll".
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .clipShape(RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous))
            .hushGlass(in: RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous))
    }

    @ViewBuilder
    private var settings: some View {
        switch controls {
        case .none:
            EmptyView()
        case .tone:
            ToneFrequencyPicker(selected: source.toneFrequency) { frequency in
                viewModel.updateToneFrequency(for: source, frequency: frequency)
            }
        case .beat:
            BinauralRangePicker(selected: source.binauralRange) { range in
                viewModel.updateBinaural(for: source, range: range, frequency: range.defaultFrequency)
            }
            Text(source.subtitle)
                .font(.footnote)
                .foregroundStyle(HushPalette.textPrimary.opacity(0.8))
                .padding(.horizontal, 16)
        case .masking:
            MaskingStrengthSlider(strength: $maskingStrength)
                .onChange(of: maskingStrength) {
                    guard maskingStrength != (source.maskingStrength ?? 0.5) else { return }
                    viewModel.updateMaskingStrength(for: source, strength: maskingStrength)
                }
                .padding(.horizontal, 16)
        case .character(let control):
            CharacterSlider(control: control, value: $character)
                .onChange(of: character) {
                    guard character != (source.character ?? CharacterControl.defaultValue) else { return }
                    viewModel.updateCharacter(for: source, value: character)
                }
                .padding(.horizontal, 16)
        }
        if source.type.supportsMotion {
            MotionPicker(selection: Binding(
                get: { source.effectiveMotion },
                set: { viewModel.updateMotion(for: source, value: $0) }
            ))
        }
    }

    private func relinkControls(_ missing: UserSoundAsset) -> some View {
        HStack(spacing: 12) {
            Text(relinkError ?? "This sound's file is missing.")
                .font(.footnote.weight(.medium))
                .foregroundStyle(HushPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                showRelinkPicker = true
            } label: {
                Text("Relink")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HushPalette.onAccent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(HushPalette.accent, in: Capsule())
            }
            .buttonStyle(HushPressButtonStyle())
            .accessibilityLabel("Relink \(missing.displayName)")
        }
        .padding(.horizontal, 16)
    }

    private func relink(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first,
              let asset = missingUserAsset else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try library.relink(asset, to: url)
            relinkError = nil
            // One relink path for every entry point (here and Settings →
            // Imported Sounds): the view model re-attaches every layer using
            // this asset and clears the missing banner.
            viewModel.handleUserAssetRelinked(assetID: asset.assetID)
        } catch {
            let message = (error as? UserSoundImportError)?.errorDescription
                ?? "Couldn't relink this file."
            relinkError = message
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

/// The settings of its own a layer has, besides motion.
enum LayerControls: Equatable {
    case none, tone, beat, masking
    case character(CharacterControl)

    init(_ type: SoundType) {
        switch type {
        case .pureTone, .drone: self = .tone
        case .binauralBeats, .isochronicTones, .monauralBeats: self = .beat
        case .speechMasking: self = .masking
        default: self = type.characterControl.map(Self.character) ?? .none
        }
    }
}
#endif
