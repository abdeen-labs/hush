#if os(iOS)
import SwiftUI
import SwiftData

struct EditPresetSheet: View {
    let preset: Preset
    let onSave: (Preset, [SoundSource]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var sources: [SoundSource]
    @State private var showAddSound = false
    @State private var showDiscardConfirmation = false

    init(preset: Preset, onSave: @escaping (Preset, [SoundSource]) -> Void) {
        self.preset = preset
        self.onSave = onSave
        _sources = State(initialValue: preset.sources)
    }

    /// Any edit at all: layers added, removed, or retuned.
    private var hasChanges: Bool {
        sources != preset.sources
    }

    private var isFull: Bool {
        sources.count >= AudioConstants.maxSimultaneousSources
    }

    private var palette: SeascapePalette {
        .palette(for: SeascapeState.mood(for: sources), isDark: colorScheme == .dark)
    }

    private func change(_ edit: () -> Void) {
        withAnimation(reduceMotion ? nil : HushMotion.standard, edit)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    portrait
                        .padding(.bottom, 8)

                    ForEach($sources) { $source in
                        EditSourceRow(source: $source, tint: palette.faderTint) {
                            change { sources.removeAll { $0.id == source.id } }
                        }
                    }

                    if isFull {
                        Text("Mix is full: \(sources.count) of \(AudioConstants.maxSimultaneousSources) sounds")
                            .font(.footnote)
                            .foregroundStyle(HushPalette.textSecondary)
                            .padding(.vertical, 12)
                    } else {
                        addButton
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(SheetBackdrop())
            .navigationTitle("Edit Scene")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges {
                            showDiscardConfirmation = true
                        } else {
                            dismiss()
                        }
                    }
                    .foregroundStyle(HushPalette.textSecondary)
                    .confirmationDialog(
                        "Discard changes?",
                        isPresented: $showDiscardConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    } message: {
                        Text("Your edits to \u{201C}\(preset.name)\u{201D} haven't been saved.")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(preset, sources)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(sources.isEmpty ? HushPalette.textMuted : HushPalette.textPrimary)
                    .disabled(sources.isEmpty)
                }
            }
        }
        .environment(\.seascapeMood, SeascapeState.mood(for: sources))
        .tint(HushPalette.accentSoft)
        // Swipe-down would silently drop edits; Cancel asks first instead.
        .interactiveDismissDisabled(hasChanges)
        .sensoryFeedback(.impact(weight: .light), trigger: sources.count)
        .sheet(isPresented: $showAddSound) {
            SoundPickerGrid(activeSources: sources) { type in
                var source = SoundSource(type: type, volume: AudioConstants.defaultSourceVolume)
                if type == .pureTone || type == .drone {
                    source.toneFrequency = TonePreset.hz432.frequency
                }
                change { sources.append(source) }
            } onSelectAsset: { asset in
                change { sources.append(SoundSource(asset: asset, volume: AudioConstants.defaultSourceVolume)) }
            } onRemove: { source in
                change { sources.removeAll { $0.id == source.id } }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    /// The scene as it looks with these layers, changing as they do.
    private var portrait: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(preset.name)
                .font(.system(.title, design: .serif).weight(.semibold))
                .foregroundStyle(HushPalette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(sources.isEmpty ? "No sounds" : "\(sources.count) sound\(sources.count == 1 ? "" : "s")")
                .font(.subheadline)
                .foregroundStyle(HushPalette.textPrimary.opacity(0.78))
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .padding(.top, 92)
        .background {
            SceneArt(sources: sources, id: preset.id, horizon: 0.42)
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : HushMotion.tide, value: sources)
        }
        .clipShape(RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var addButton: some View {
        Button { showAddSound = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.bold))
                Text("Add Sounds")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(HushPalette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(HushPalette.outlineStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(HushPressButtonStyle())
    }
}

// MARK: - Source Row (local editing, no engine interaction)

private struct EditSourceRow: View {
    @Binding var source: SoundSource
    let tint: Color
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LevelFader(
                title: source.displayName,
                icon: source.displayIcon,
                level: $source.volume,
                tint: tint,
                trailingInset: 52
            )
            .overlay(alignment: .trailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HushPalette.textPrimary.opacity(0.75))
                        .frame(width: 48)
                        .frame(minHeight: 44, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HushPressButtonStyle())
                .accessibilityLabel("Remove \(source.displayName)")
            }

            Group {
                switch source.type {
                case .pureTone, .drone:
                    ToneFrequencyPicker(selected: source.toneFrequency) { source.toneFrequency = $0 }
                case .binauralBeats, .isochronicTones, .monauralBeats:
                    BinauralRangePicker(selected: source.binauralRange) { range in
                        source.binauralRange = range
                        source.binauralFrequency = range.defaultFrequency
                    }
                case .speechMasking:
                    MaskingStrengthSlider(strength: Binding(
                        get: { source.maskingStrength ?? 0.5 },
                        // The slider writes its value back on appearing;
                        // that alone isn't an edit.
                        set: { if $0 != source.maskingStrength ?? 0.5 { source.maskingStrength = $0 } }
                    ))
                    .padding(.horizontal, 16)
                default:
                    if let control = source.type.characterControl {
                        CharacterSlider(control: control, value: Binding(
                            get: { source.character ?? CharacterControl.defaultValue },
                            set: { if $0 != source.character ?? CharacterControl.defaultValue { source.character = $0 } }
                        ))
                        .padding(.horizontal, 16)
                    }
                }
                if source.type.supportsMotion {
                    MotionPicker(selection: Binding(
                        get: { source.effectiveMotion },
                        set: { source.motion = $0 == .still ? nil : $0 }
                    ))
                }
            }
            .padding(.bottom, 6)
        }
        .accessibilityElement(children: .contain)
    }
}
#endif
