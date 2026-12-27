#if os(macOS)
import SwiftUI

/// The scene list. A click plays; dragging reorders.
struct MacSidebar: View {
    @Bindable var model: MacModel
    @AppStorage("macHiddenScenesExpanded") private var showsHidden = false

    private var player: PlayerViewModel { model.player }

    var body: some View {
        List(selection: Binding(get: { player.currentPreset?.id }, set: select)) {
            Button { player.randomMix() } label: {
                MacRandomRow()
            }
            .buttonStyle(.plain)
            .selectionDisabled()

            Section("Scenes") {
                ForEach(model.scenes.entries) { entry in
                    MacSceneRow(
                        entry: entry,
                        isPlaying: player.isPlaying && player.currentPreset?.id == entry.id,
                        isRenaming: model.renamingSceneID == entry.id,
                        onRename: { model.rename(entry.id, to: $0) },
                        onCancelRename: { model.renamingSceneID = nil }
                    )
                    .tag(entry.id)
                    .contextMenu { MacSceneActions(model: model, entry: entry) }
                    .accessibilityAction(named: "Move Up") { model.scenes.move(entry.id, by: -1) }
                    .accessibilityAction(named: "Move Down") { model.scenes.move(entry.id, by: 1) }
                }
                .onMove { model.scenes.move(fromOffsets: $0, toOffset: $1) }
            }

            if !model.scenes.hidden.isEmpty {
                Section("Hidden", isExpanded: $showsHidden) {
                    ForEach(model.scenes.hidden) { preset in
                        HStack(spacing: 10) {
                            MacSceneThumbnail(sources: preset.sources, id: preset.id)
                                .opacity(0.5)
                            Text(preset.name)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Button("Show") { model.scenes.show(preset.id) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Show \(preset.name)")
                        }
                        .selectionDisabled()
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func select(_ id: UUID?) {
        guard let id, id != player.currentPreset?.id, let entry = model.scenes.entry(id) else { return }
        model.play(entry.preset)
    }
}

/// Everything that can be done to one scene. The sidebar's context menu and
/// the Scenes menu share it.
struct MacSceneActions: View {
    let model: MacModel
    let entry: MacSceneEntry

    var body: some View {
        Button("Rename\u{2026}") { model.beginRenaming(entry.id) }
        SceneShareLink(scene: entry.preset)
        if entry.canReset {
            Button("Reset to Original\u{2026}") {
                model.showMainWindow()
                model.confirmation = .reset(entry)
            }
        }
        if entry.canHide {
            Button("Hide") { model.hide(entry) }
        }
        if entry.canDelete {
            Divider()
            Button("Delete\u{2026}", role: .destructive) {
                model.showMainWindow()
                model.confirmation = .delete(entry)
            }
        }
    }
}

/// A scene's weather in miniature. Its own composition: at this size the
/// moon has to be bigger than on a card.
struct MacSceneThumbnail: View {
    let sources: [SoundSource]
    let id: UUID
    var size = CGSize(width: 44, height: 32)

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        var state = SeascapeState(sources: sources, isDark: colorScheme == .dark)
        state.altitude = 0.45
        state.moonX = 0.66
        state.horizon = 0.56
        state.moonRadius = 0.21
        return SeascapeView(state: state, isAnimating: false, phase: Double(id.uuid.0) * 1.7 + 12)
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(HushPalette.outline, lineWidth: 1))
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
    }
}

private struct MacRandomRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "dice")
                .font(.body)
                .frame(width: 44, height: 32)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text("Random Mix")
                .foregroundStyle(HushPalette.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

private struct MacSceneRow: View {
    let entry: MacSceneEntry
    let isPlaying: Bool
    let isRenaming: Bool
    let onRename: (String) -> Void
    let onCancelRename: () -> Void

    @State private var name = ""
    @FocusState private var isFieldFocused: Bool

    private var summary: String { soundSourceSummary(entry.preset.sources) }

    var body: some View {
        HStack(spacing: 10) {
            MacSceneThumbnail(sources: entry.preset.sources, id: entry.id)
            if isRenaming {
                TextField("Scene name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isFieldFocused)
                    .onSubmit { onRename(name) }
                    .onExitCommand(perform: onCancelRename)
                    .onAppear {
                        name = entry.preset.name
                        isFieldFocused = true
                    }
                    .onChange(of: isFieldFocused) { was, now in
                        // Clicking away keeps the new name, as in Finder.
                        if was, !now, isRenaming { onRename(name) }
                    }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    // A fixed color: the system's fades below the summary
                    // under it when another app is in front.
                    Text(entry.preset.name)
                        .foregroundStyle(HushPalette.textPrimary)
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isPlaying {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: isRenaming ? .contain : .combine)
        .accessibilityLabel(isRenaming ? "" : "\(entry.preset.name). \(summary)")
        .accessibilityValue(isPlaying ? "Playing" : "")
        .help(summary)
    }
}

/// Name and symbol for a new scene.
struct MacSaveSceneSheet: View {
    let model: MacModel

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = PlayerViewModel.sceneIconChoices[0]
    @FocusState private var isFieldFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SceneArt(sources: model.player.activeSources, id: UUID(uuidString: "8B1ECE4B-7261-4607-8A58-521AAE1BE7F0")!)
                .frame(height: 130)
                .clipShape(RoundedRectangle(cornerRadius: HushRadius.sm, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text(trimmedName.isEmpty ? model.player.suggestedSceneName : trimmedName)
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(HushPalette.textPrimary)
                        .lineLimit(1)
                        .padding(14)
                }
                .accessibilityHidden(true)

            TextField("Name", text: $name, prompt: Text(model.player.suggestedSceneName))
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($isFieldFocused)
                .onSubmit(save)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(PlayerViewModel.sceneIconChoices, id: \.self) { symbol in
                    let isSelected = symbol == icon
                    Button { icon = symbol } label: {
                        Image(systemName: symbol)
                            .font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(isSelected ? HushPalette.chipActive : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? HushPalette.accentSoft : HushPalette.outline, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(HushSymbolName.label(for: symbol))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { isFieldFocused = true }
    }

    /// An empty field means the suggested name shown in it.
    private func save() {
        model.saveNewScene(name: trimmedName.isEmpty ? model.player.suggestedSceneName : trimmedName, icon: icon)
        dismiss()
    }
}
#endif
