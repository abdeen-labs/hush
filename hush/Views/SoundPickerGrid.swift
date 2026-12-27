#if os(iOS)
import Accessibility
import SwiftUI
import UniformTypeIdentifiers

/// The sound library. Every category is a stretch of its own seascape, and
/// several sounds can go in (or come out) in one visit; the tray at the
/// bottom is the mix so far.
struct SoundPickerGrid: View {
    let activeSources: [SoundSource]
    let onSelect: (SoundType) -> Void
    let onSelectAsset: (SoundAsset) -> Void
    /// Takes a layer back out. Without it, sounds already in the mix are
    /// marked but can't be tapped off.
    var onRemove: ((SoundSource) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(UserSoundLibrary.self) private var library
    @State private var showFileImporter = false
    @State private var pendingImportURL: ImportURL?
    @State private var importerError: String?
    @State private var searchQuery = ""
    @State private var preview = SoundPreviewPlayer()
    @State private var recents = RecentSounds()
    /// The Recent row as it was on opening. Live, it would reshuffle under
    /// the finger with every sound added.
    @State private var openingRecents: [PickerSound]?
    @State private var currentShelf: String?
    @State private var size = CGSize(width: 375, height: 600)
    @State private var fullNudges = 0
    /// Two across on a 375pt phone; grows with the text, so words don't
    /// start to hyphenate.
    @ScaledMetric(relativeTo: .subheadline) private var minCardWidth: CGFloat = 156
    /// Horizontal rows bleed to the edge, except where the system keeps
    /// controls there (iPhone Duo, closed).
    @State private var hasTrailingInset = false

    private var isSearching: Bool {
        !SoundSearch.normalized(searchQuery).isEmpty
    }

    private var isFull: Bool {
        activeSources.count >= AudioConstants.maxSimultaneousSources
    }

    private var columnCount: Int {
        if dynamicTypeSize.isAccessibilitySize { return 1 }
        let usable = size.width - 32
        return max(1, min(5, Int((usable + 8) / (minCardWidth + 8))))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !isSearching {
                    ShelfStrip(shelves: SoundLibraryShelves.all, current: currentShelf) { id in
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { currentShelf = id }
                    }
                    .padding(.trailing, hasTrailingInset ? 1 : 0)
                    .clipped()
                }

                ScrollView {
                    // Not lazy: jumping to a shelf needs every shelf's real
                    // height, and a lazy stack lands in the wrong one.
                    VStack(alignment: .leading, spacing: 28) {
                        if isSearching {
                            searchResults
                        } else {
                            recentShelf
                            if !library.allSoundAssets.isEmpty { importsShelf }
                            ForEach(SoundLibraryShelves.all) { shelf in
                                section(shelf)
                            }
                            if library.allSoundAssets.isEmpty { importsShelf }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .scrollPosition(id: $currentShelf, anchor: .top)
                .scrollDismissesKeyboard(.immediately)
            }
            .background(SheetBackdrop())
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.trailing > 0 } action: { hasTrailingInset = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) { tray }
            .sensoryFeedback(.impact(weight: .light), trigger: preview.previewingID) { _, new in
                new != nil
            }
            .sensoryFeedback(.selection, trigger: activeSources.count)
            .sensoryFeedback(.warning, trigger: fullNudges)
            .navigationTitle("Sounds")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search sounds"
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: startImport) {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .foregroundStyle(HushPalette.textPrimary)
                    .accessibilityLabel("Import sound")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        preview.stop()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(HushPalette.textPrimary)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first { pendingImportURL = ImportURL(url: first) }
                case .failure(let error):
                    flashError(error.localizedDescription)
                }
            }
            .sheet(item: $pendingImportURL) { wrap in
                ImportSoundSheet(mode: .newImport(sourceURL: wrap.url), library: library) { newAsset in
                    // Straight into the mix, as long as there's room.
                    if let resolved = library.asset(withID: newAsset.assetID) {
                        tap(.asset(resolved))
                    }
                }
            }
            .onAppear {
                guard openingRecents == nil else { return }
                openingRecents = recents.visible(excluding: activeSources) { id in
                    library.asset(withID: id) ?? SoundAssetRegistry.asset(withID: id)
                }
            }
            // Swipe-down and Done both end here; the explicit stops
            // elsewhere just make them cut the preview immediately.
            .onDisappear { preview.stop() }
        }
        .environment(\.seascapeMood, SeascapeState.mood(for: activeSources))
        .tint(HushPalette.accentSoft)
    }

    // MARK: - Tray

    private var tray: some View {
        VStack(spacing: 8) {
            if let importerError {
                InlineErrorBar(message: importerError) {
                    withAnimation(HushMotion.quick) { self.importerError = nil }
                }
                .transition(.opacity)
            }
            // Half-height sheets on small phones have no room for the words.
            MixTray(
                sources: activeSources,
                showsCaption: size.height > 300 && !dynamicTypeSize.isAccessibilitySize || isFull,
                nudges: fullNudges,
                onRemove: onRemove.map { _ in { source in remove([source], named: source.displayName) } }
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        // Cards sink into the backdrop before they reach the tray: it's
        // painted like them, and would get lost on top.
        .background {
            SheetBackdrop()
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                }
                .allowsHitTesting(false)
        }
    }

    // MARK: - Cards

    /// Every card in the picker, so shelves, recents, imports and search
    /// share one tap path, one preview path and one look.
    @ViewBuilder
    private func card(_ sound: PickerSound, caption: String? = nil) -> some View {
        let isMissing = isMissingImport(sound)
        let previewAsset: SoundAsset? = {
            guard case .asset(let asset) = sound, !isMissing else { return nil }
            return asset
        }()
        let isPreviewing = previewAsset != nil && preview.previewingID == sound.id
        let isInMix = sound.isActive(in: activeSources)

        let button = Button { tap(sound) } label: {
            SoundCard(
                sound: sound,
                caption: caption,
                isInMix: isInMix,
                hasPreview: previewAsset != nil,
                isPreviewing: isPreviewing,
                isMissing: isMissing,
                isDimmed: isFull && !isInMix
            )
        }
        .accessibilityLabel(sound.title)
        .accessibilityValue(cardValue(caption: caption, isInMix: isInMix, isPreviewing: isPreviewing, isMissing: isMissing))
        .accessibilityHint(cardHint(isInMix: isInMix))
        .accessibilityAddTraits(isInMix ? .isSelected : [])

        if let previewAsset {
            button
                .buttonStyle(SoundCardButtonStyle { togglePreview(previewAsset) })
                .accessibilityAction(named: isPreviewing ? "Stop preview" : "Preview") {
                    togglePreview(previewAsset)
                }
                .overlay(alignment: .leading) {
                    // VoiceOver has the action above; a second element per
                    // card would double the swipes through the library.
                    PreviewButton(isPreviewing: isPreviewing) { togglePreview(previewAsset) }
                        .accessibilityHidden(true)
                }
        } else {
            // Generated sounds and missing imports have nothing to preview.
            button.buttonStyle(HushPressButtonStyle())
        }
    }

    private func cardValue(caption: String?, isInMix: Bool, isPreviewing: Bool, isMissing: Bool) -> String {
        var parts: [String] = []
        if isInMix { parts.append("In your mix") }
        if isPreviewing { parts.append("Previewing") }
        if isMissing { parts.append("File missing") }
        if let caption { parts.append(caption) }
        return parts.joined(separator: ", ")
    }

    private func cardHint(isInMix: Bool) -> String {
        if isInMix { return onRemove == nil ? "" : "Removes it from your mix" }
        return isFull ? "Your mix is full" : "Adds it to your mix"
    }

    private func tap(_ sound: PickerSound) {
        switch SoundTap.action(for: sound, in: activeSources, canRemove: onRemove != nil) {
        case .add:
            SoundPicking.add(sound, preview: preview, recents: recents,
                             onSelect: onSelect, onSelectAsset: onSelectAsset)
            // `activeSources` here is still the mix from before the tap.
            announce("Added \(sound.title). \(activeSources.count + 1) of \(AudioConstants.maxSimultaneousSources) sounds")
        case .remove(let layers):
            remove(layers, named: sound.title)
        case .alreadyAdded:
            announce("\(sound.title) is already in your mix")
        case .mixFull:
            fullNudges += 1
            announce("Your mix is full. Remove a sound to add \(sound.title)")
        }
    }

    private func remove(_ layers: [SoundSource], named name: String) {
        preview.stop()
        layers.forEach { onRemove?($0) }
        announce("Removed \(name)")
    }

    private func togglePreview(_ asset: SoundAsset) {
        switch preview.toggle(asset) {
        case .started: announce("Previewing \(asset.displayName)")
        case .stopped: announce("Preview stopped")
        case .unavailable: announce("No preview for \(asset.displayName)")
        }
    }

    private func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    /// A user import whose file is gone. Same test as the mixer row (the
    /// library's flag), plus a live check for files removed since `verify()`.
    private func isMissingImport(_ sound: PickerSound) -> Bool {
        guard case .asset(let asset) = sound, asset.isUserImported else { return false }
        if let uuid = UserSoundAsset.uuid(fromAssetID: asset.id),
           library.assetsByID[uuid]?.isMissing == true {
            return true
        }
        return asset.resolvedURL == nil
    }

    // MARK: - Shelves

    private func section(_ shelf: SoundShelf) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ShelfBanner(shelf: shelf)
            CardRows(items: shelf.sounds, columns: columnCount) { card($0) }
        }
        .id(shelf.id)
    }

    @ViewBuilder private var recentShelf: some View {
        if let sounds = openingRecents, !sounds.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                MoodSectionHeader("Recent")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(sounds) { sound in
                            card(sound, caption: SoundLibraryShelves.caption(for: sound))
                                .containerRelativeFrame(.horizontal) { length, _ in
                                    recentCardWidth(in: length)
                                }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                // Bleed to the sheet edges while the first card stays
                // aligned with the title.
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .padding(.leading, -16)
                .padding(.trailing, hasTrailingInset ? 0 : -16)
            }
            .id("recent")
        }
    }

    /// The same width as the shelves' cards, minus a little so the next one
    /// peeks in and the row reads as scrollable.
    private func recentCardWidth(in length: CGFloat) -> CGFloat {
        let columns = CGFloat(columnCount)
        return max(120, (length - 8 * (columns - 1)) / columns - 14)
    }

    private var importsShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            MoodSectionHeader("My Sounds")
            CardRows(items: library.allSoundAssets.map(PickerSound.asset), columns: columnCount) { card($0) }
            Button(action: startImport) {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                    Text("Import a sound")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HushPalette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    RoundedRectangle(cornerRadius: SoundCard.radius, style: .continuous)
                        .strokeBorder(HushPalette.outlineStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(HushPressButtonStyle())
            .accessibilityHint("Picks an audio file from your device")
        }
        .id("imports")
    }

    private func startImport() {
        preview.stop()
        showFileImporter = true
    }

    // MARK: - Search

    @ViewBuilder private var searchResults: some View {
        let query = SoundSearch.normalized(searchQuery)
        let results = SoundLibraryShelves.search(query, imports: library.allSoundAssets)

        if results.isEmpty {
            VStack(spacing: 6) {
                Text("Nothing called \u{201C}\(query)\u{201D}")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                Text("You can import a sound of your own.")
                    .font(.subheadline)
                    .foregroundStyle(HushPalette.textSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(results.count) sound\(results.count == 1 ? "" : "s")")
                    .font(.subheadline)
                    .foregroundStyle(HushPalette.textSecondary)
                CardRows(items: results, columns: columnCount) { sound in
                    card(sound, caption: SoundLibraryShelves.caption(for: sound))
                }
            }
        }
    }

    private func flashError(_ message: String) {
        withAnimation(HushMotion.quick) { importerError = message }
        // The bar is visual-only; without this a VoiceOver user picking an
        // unreadable file hears nothing. No auto-dismiss either: people need
        // time to read it, and it has its own dismiss button.
        announce(message)
    }
}

// MARK: - Pieces

/// Rows of equal-height cards.
private struct CardRows<Card: View>: View {
    let items: [PickerSound]
    let columns: Int
    @ViewBuilder let card: (PickerSound) -> Card

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(items[start..<min(start + columns, items.count)]) { card($0) }
                    // Keep a short last row on the grid.
                    ForEach(0..<max(0, start + columns - items.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A shelf's title over its own weather.
private struct ShelfBanner: View {
    let shelf: SoundShelf

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(shelf.title)
                .font(.system(.title3, design: .serif).weight(.semibold))
            Spacer(minLength: 0)
            if let note = shelf.note {
                Text(note).font(.caption.weight(.medium))
            }
        }
        .foregroundStyle(HushPalette.textPrimary)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .padding(.top, 48)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SceneArt(sources: shelf.artSources, id: artID, moonX: 0.84, horizon: 0.36)
        }
        .clipShape(RoundedRectangle(cornerRadius: HushRadius.md, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Picks which moment of the sea this shelf shows; any stable value.
    private var artID: UUID {
        let seed = UInt8(truncatingIfNeeded: shelf.id.unicodeScalars.reduce(0) { $0 &+ $1.value &* 7 })
        return UUID(uuid: (seed, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    }
}

/// Jump bar: one chip of water per shelf.
private struct ShelfStrip: View {
    let shelves: [SoundShelf]
    let current: String?
    let onPick: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shelves) { shelf in
                        chip(shelf)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .onChange(of: current) { _, id in
                guard let id else { return }
                withAnimation(HushMotion.standard) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func chip(_ shelf: SoundShelf) -> some View {
        let isCurrent = shelf.id == current
        return Button { onPick(shelf.id) } label: {
            MoodChip(title: shelf.shortTitle, icon: shelf.icon, mood: shelf.mood, isSelected: isCurrent)
        }
        .buttonStyle(HushPressButtonStyle())
        .accessibilityLabel(shelf.title)
        .accessibilityHint("Jumps to this category")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .id(shelf.id)
    }
}

private struct PreviewButton: View {
    let isPreviewing: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth = SoundCard.iconWidth

    var body: some View {
        Button(action: action) {
            Image(systemName: isPreviewing ? "waveform" : "play.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(HushPalette.textPrimary)
                .symbolEffect(
                    .variableColor.iterative.dimInactiveLayers,
                    options: .repeating,
                    isActive: isPreviewing && !reduceMotion
                )
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: max(44, SoundCard.leadingInset + iconWidth + 6))
                .frame(minHeight: 44, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(HushPressButtonStyle())
    }
}

/// The mix so far, on its own water: six moorings, filled as sounds go in.
/// Tap one to take it out.
private struct MixTray: View {
    let sources: [SoundSource]
    let showsCaption: Bool
    let nudges: Int
    let onRemove: ((SoundSource) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let limit = AudioConstants.maxSimultaneousSources
    private static let artID = UUID(uuid: (40, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    /// The same place with less weather, which would be noise at this size.
    private var calmSources: [SoundSource] {
        sources.map { source in
            var source = source
            source.volume *= 0.35
            return source
        }
    }

    private var caption: String {
        if sources.isEmpty { return "Nothing in the mix yet" }
        return sources.count >= limit ? "Mix is full" : "\(sources.count) of \(limit) in the mix"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsCaption {
                Text(caption)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .contentTransition(.numericText())
                    .padding(.leading, 6)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                ForEach(0..<max(limit, sources.count), id: \.self) { index in
                    slot(index < sources.count ? sources[index] : nil)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, showsCaption ? 12 : 6)
        .padding(.bottom, 6)
        .background {
            SceneArt(sources: calmSources, id: Self.artID, moonX: 0.88, horizon: 0.42)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(HushPalette.outlineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.7), value: sources)
        .keyframeAnimator(initialValue: 0.0, trigger: nudges) { [reduceMotion] content, offset in
            content.offset(x: reduceMotion ? 0 : offset)
        } keyframes: { _ in
            CubicKeyframe(-7, duration: 0.07)
            CubicKeyframe(6, duration: 0.09)
            CubicKeyframe(-3, duration: 0.09)
            CubicKeyframe(0, duration: 0.1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(caption)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous)
    }

    @ViewBuilder
    private func slot(_ source: SoundSource?) -> some View {
        if let source {
            Button { onRemove?(source) } label: {
                Image(systemName: source.displayIcon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .frame(width: 38, height: 38)
                    .hushGlass(in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HushPressButtonStyle())
            .disabled(onRemove == nil)
            .accessibilityLabel(onRemove == nil ? source.displayName : "Remove \(source.displayName)")
            .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
            .id(source.id)
        } else {
            Circle()
                .strokeBorder(HushPalette.textPrimary.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [3, 4]))
                .frame(width: 34, height: 34)
                .frame(minWidth: 40, minHeight: 44)
                .accessibilityHidden(true)
        }
    }
}

/// Dismissible error line shared by the picker and the import list.
struct InlineErrorBar: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(HushPalette.danger)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundStyle(HushPalette.textPrimary)
            Spacer(minLength: 8)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HushPalette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Dismiss error")
        }
        .padding(.leading, 14)
        .padding(.vertical, 4)
        .padding(.trailing, 4)
        .hushPanel(radius: HushRadius.sm)
    }
}
#endif
