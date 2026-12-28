import SwiftUI

extension SoundSource {
    var subtitle: String {
        switch type {
        case .binauralBeats, .isochronicTones, .monauralBeats:
            return binauralRange?.description ?? "Generated live"
        case .speechMasking:
            let pct = Int((maskingStrength ?? 0.5) * 100)
            return "Strength: \(pct)%"
        case .pureTone, .drone:
            if let freq = toneFrequency { return "\(Int(freq)) Hz" }
            return "432 Hz"
        case .sampleAsset:
            if let asset = resolvedAsset {
                return asset.category.rawValue
            }
            return "Recorded loop"
        default:
            if let control = type.characterControl {
                return "\(control.title): \(Int(((character ?? CharacterControl.defaultValue) * 100).rounded()))%"
            }
            return type.isGenerated ? "Generated live" : "Recorded loop"
        }
    }
}

// MARK: - Shared Pickers
//
// One set of controls for the live mix, the scene editor and the Mac app.
// Callers own the state and the write path.

/// Shared chip style for picker rows (also reused by ImportSoundSheet).
/// Target height is 44pt to satisfy WCAG 2.5.8. Selection is never shown by
/// color alone: the selected chip also carries a checkmark and an outline.
/// Callers add the `.isSelected` trait on the Button.
struct HushChipLabel: View {
    let text: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 5) {
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.footnote.weight(.semibold))
        }
        .foregroundStyle(isSelected ? HushPalette.textPrimary : HushPalette.textSecondary)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(
            Capsule()
                .fill(isSelected ? HushPalette.chipActive : HushPalette.chipMuted)
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? HushPalette.accentSoft : Color.clear, lineWidth: 1)
                )
        )
    }
}

struct ToneFrequencyPicker: View {
    let selected: Float?
    let onSelect: (Float) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(TonePreset.allCases) { preset in
                    let isSelected = selected == preset.frequency
                    Button { onSelect(preset.frequency) } label: {
                        HushChipLabel(text: preset.label, isSelected: isSelected)
                    }
                    .buttonStyle(HushPressButtonStyle())
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .animation(reduceMotion ? nil : HushMotion.quick, value: selected)
                }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

struct BinauralRangePicker: View {
    let selected: BinauralRange?
    let onSelect: (BinauralRange) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(BinauralRange.allCases) { range in
                    let isSelected = selected == range
                    Button { onSelect(range) } label: {
                        HushChipLabel(text: range.rawValue, isSelected: isSelected)
                    }
                    .buttonStyle(HushPressButtonStyle())
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .animation(reduceMotion ? nil : HushMotion.quick, value: selected)
                }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

struct MaskingStrengthSlider: View {
    @Binding var strength: Float

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Masking strength")
                    .font(.caption)
                    .foregroundStyle(HushPalette.textSecondary)
                Spacer()
                Text("\(Int(strength * 100))%")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HushPalette.textSecondary)
                    .monospacedDigit()
            }
            Slider(value: $strength, in: 0...1)
            .tint(HushPalette.accentSoft)
            .accessibilityLabel("Masking strength")
            .accessibilityValue("\(Int(strength * 100)) percent")
        }
        // Subtle click every 10% during drag — matches TimerView's per-detent
        // model so the haptic language is consistent across sliders.
        .sensoryFeedback(.selection, trigger: Int(strength * 10))
    }
}

/// The one control of a synthesized texture (`SoundType.characterControl`).
/// The ends are named because "Seat" or "Swell" at 70% says little alone.
struct CharacterSlider: View {
    let control: CharacterControl
    @Binding var value: Float

    private var percent: Int { Int((value * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(control.title)
                    .font(.caption)
                    .foregroundStyle(HushPalette.textSecondary)
                Spacer()
                Text("\(percent)%")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HushPalette.textSecondary)
                    .monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: 0...1)
                .tint(HushPalette.accentSoft)
                .accessibilityLabel(control.title)
                .accessibilityValue("\(percent) percent")
                .accessibilityHint("From \(control.lowLabel) to \(control.highLabel)")
            HStack {
                Text(control.lowLabel)
                Spacer()
                Text(control.highLabel)
            }
            .font(.caption2)
            .foregroundStyle(HushPalette.textSecondary)
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: Int(value * 10))
    }
}

/// Still, Sway or Orbit for one layer. Offer it only where
/// `SoundType.supportsMotion` is true.
struct MotionPicker: View {
    @Binding var selection: LayerMotion

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Motion")
                .font(.caption)
                .foregroundStyle(HushPalette.textSecondary)
                .padding(.horizontal, 16)
                .accessibilityHidden(true)
            chips
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Motion")
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(LayerMotion.allCases) { motion in
                    let isSelected = selection == motion
                    Button { selection = motion } label: {
                        HushChipLabel(text: motion.label, isSelected: isSelected)
                    }
                    .buttonStyle(HushPressButtonStyle())
                    .accessibilityLabel(motion.label)
                    .accessibilityHint(motion.spokenDescription)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .animation(reduceMotion ? nil : HushMotion.quick, value: selection)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - Sound picker search

/// Pure helpers behind the "Add Sound" picker: which assets are already in
/// the mix, and the search filter.
enum SoundSearch {
    /// Assets already layered, so the picker doesn't offer them twice.
    /// Legacy-typed sources (`.rain`, `.ocean`…) carry no `assetID` but play
    /// their type's default asset, so they count too.
    static func activeAssetIDs(in sources: [SoundSource]) -> Set<String> {
        Set(sources.compactMap { $0.assetID ?? $0.type.defaultAssetID })
    }

    static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Case- and diacritic-insensitive substring match. An empty query
    /// matches everything.
    static func matches(_ name: String, query: String) -> Bool {
        let query = normalized(query)
        guard !query.isEmpty else { return true }
        return name.localizedStandardContains(query)
    }

    static func filter(_ assets: [SoundAsset], query: String) -> [SoundAsset] {
        assets.filter { matches($0.displayName, query: query) }
    }
}

// MARK: - Picking a sound

enum SoundPicking {
    /// The one add path behind every card: end the preview, remember the
    /// sound for the Recent row, hand it to the caller. Static so tests can
    /// drive it without a view.
    static func add(
        _ sound: PickerSound,
        preview: SoundPreviewPlayer,
        recents: RecentSounds,
        onSelect: (SoundType) -> Void,
        onSelectAsset: (SoundAsset) -> Void
    ) {
        preview.stop()
        recents.record(sound)
        switch sound {
        case .generated(let type): onSelect(type)
        case .asset(let asset): onSelectAsset(asset)
        }
    }
}
