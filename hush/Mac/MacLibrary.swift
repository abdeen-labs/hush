#if os(macOS)
import SwiftUI

/// Every sound there is. A click adds one, or takes it back out.
struct MacLibrary: View {
    let model: MacModel

    @Environment(UserSoundLibrary.self) private var library
    @State private var query = ""
    @State private var editing: UserSoundAsset?
    @State private var deleting: UserSoundAsset?
    @FocusState private var isSearching: Bool

    private var player: PlayerViewModel { model.player }

    var body: some View {
        VStack(spacing: 0) {
            searchField
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 6)

            if model.isMixFull {
                Text("That's all six layers. Remove one to add another.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            list
        }
        .onAppear { if model.searchRequests > 0 { focusSearch() } }
        .onChange(of: model.searchRequests) { focusSearch() }
        .onDisappear { model.preview.stop() }
        .sheet(item: $editing) { asset in
            ImportSoundSheet(mode: .edit(asset: asset), library: library)
                .frame(width: 460, height: 560)
        }
        .confirmationDialog(
            "Delete \u{201C}\(deleting?.displayName ?? "")\u{201D}?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { asset in
            Button("Delete", role: .destructive) { model.deleteImport(asset) }
        } message: { _ in
            Text("Scenes that use this sound will skip it.")
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search sounds", text: $query)
                .textFieldStyle(.plain)
                .focused($isSearching)
                .onExitCommand {
                    if query.isEmpty { isSearching = false } else { query = "" }
                }
                .onSubmit(addTopResult)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(.quaternary.opacity(0.7), in: Capsule())
    }

    private var list: some View {
        List {
            let imported = SoundSearch.filter(library.allSoundAssets, query: query)
            let live = SoundType.liveSounds.filter { SoundSearch.matches($0.rawValue, query: query) }
            let brain = SoundType.brainSounds.filter { SoundSearch.matches($0.rawValue, query: query) }
            let recorded = Dictionary(grouping: SoundSearch.filter(SoundAssetRegistry.bundled, query: query), by: \.category)
            let isFiltering = !SoundSearch.normalized(query).isEmpty

            if isFiltering, imported.isEmpty, live.isEmpty, brain.isEmpty, recorded.isEmpty {
                Text("No sounds match \u{201C}\(SoundSearch.normalized(query))\u{201D}")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }

            if !isFiltering {
                let recent = model.recents.visible(excluding: player.activeSources) { id in
                    library.asset(withID: id) ?? SoundAssetRegistry.asset(withID: id)
                }.prefix(4)
                if !recent.isEmpty {
                    Section("Recent") {
                        ForEach(recent) { row($0) }
                    }
                }
            }

            if !isFiltering || !imported.isEmpty {
                Section("Imported") {
                    ForEach(imported) { row(.asset($0)) }
                    if !isFiltering {
                        Button { model.chooseFilesToImport() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "plus")
                                    .frame(width: 22)
                                Text("Import Sound\u{2026}")
                                    .foregroundStyle(HushPalette.textPrimary)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .frame(height: 24)
                        .listRowSeparator(.hidden)
                    }
                }
            }

            if !brain.isEmpty {
                Section("Brain Sounds") {
                    ForEach(brain) { row(.generated($0)) }
                }
            }

            if !live.isEmpty {
                Section("Generated") {
                    ForEach(live) { row(.generated($0)) }
                }
            }

            ForEach(SoundCategory.allCases) { category in
                if let sounds = recorded[category] {
                    Section(category.rawValue) {
                        ForEach(sounds) { row(.asset($0)) }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func row(_ sound: PickerSound) -> some View {
        let record = record(for: sound)
        let isActive = sound.isActive(in: player.activeSources)
        MacSoundRow(
            sound: sound,
            isActive: isActive,
            isPreviewing: model.preview.previewingID == sound.id,
            isMissing: record?.isMissing == true,
            isEnabled: isActive || !model.isMixFull,
            onToggle: { withAnimation(HushMotion.standard) { model.toggle(sound) } },
            onPreview: { if case .asset(let asset) = sound { model.preview.toggle(asset) } },
            onRelink: { if let record { model.relink(record) } }
        )
        .listRowSeparator(.hidden)
        .contextMenu {
            if let record {
                Button("Edit\u{2026}") { editing = record }
                Button("Relink File\u{2026}") { model.relink(record) }
                Divider()
                Button("Delete\u{2026}", role: .destructive) { deleting = record }
            }
        }
    }

    private func record(for sound: PickerSound) -> UserSoundAsset? {
        UserSoundAsset.uuid(fromAssetID: sound.id).flatMap { library.assetsByID[$0] }
    }

    private func focusSearch() {
        // The inspector may still be sliding in; a field can't take focus
        // before it's in the window.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            isSearching = true
        }
    }

    /// Return adds the first match, so a sound is a few keystrokes away.
    private func addTopResult() {
        guard !SoundSearch.normalized(query).isEmpty else { return }
        let sounds = library.allSoundAssets.map(PickerSound.asset)
            + (SoundType.brainSounds + SoundType.liveSounds).map(PickerSound.generated)
            + SoundAssetRegistry.bundled.map(PickerSound.asset)
        guard !model.isMixFull, let first = sounds.first(where: {
            SoundSearch.matches($0.title, query: query) && !$0.isActive(in: player.activeSources)
        }) else { return }
        withAnimation(HushMotion.standard) { model.add(first) }
        query = ""
    }
}

private struct MacSoundRow: View {
    let sound: PickerSound
    let isActive: Bool
    let isPreviewing: Bool
    let isMissing: Bool
    let isEnabled: Bool
    let onToggle: () -> Void
    let onPreview: () -> Void
    let onRelink: () -> Void

    @State private var isHovering = false

    private var canPreview: Bool {
        if case .asset = sound { return !isMissing }
        return false
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    Image(systemName: isMissing ? "exclamationmark.triangle.fill" : sound.icon)
                        .foregroundStyle(isMissing ? AnyShapeStyle(HushPalette.danger) : AnyShapeStyle(.secondary))
                        .frame(width: 22)
                    Text(sound.title)
                        .foregroundStyle(HushPalette.textPrimary.opacity(isEnabled ? 1 : 0.45))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isActive {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(HushPalette.accentSoft)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(sound.title)
            .accessibilityValue(isMissing ? "File missing" : (isActive ? "In the mix" : ""))
            .accessibilityHint(isActive ? "Removes it from the mix" : "Adds it to the mix")

            if isMissing {
                Button("Relink", action: onRelink)
                    .buttonStyle(.borderless)
                    .font(.caption)
            } else if canPreview {
                Button(action: onPreview) {
                    Image(systemName: isPreviewing ? "stop.circle.fill" : "play.circle")
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isPreviewing ? AnyShapeStyle(HushPalette.accentSoft) : AnyShapeStyle(.secondary))
                // Always there for VoiceOver; drawn only under the pointer.
                .opacity(isHovering || isPreviewing ? 1 : 0)
                .help(isPreviewing ? "Stop" : "Preview")
                .accessibilityLabel(isPreviewing ? "Stop preview" : "Preview \(sound.title)")
            }
        }
        .frame(height: 24)
        .opacity(isEnabled ? 1 : 0.45)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(HushPalette.textPrimary.opacity(isHovering && isEnabled ? 0.07 : 0))
                .padding(.horizontal, -6)
        }
        .animation(HushMotion.quick, value: isHovering)
        .onHover { isHovering = $0 }
    }
}
#endif
