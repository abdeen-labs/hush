#if os(macOS)
import SwiftUI
import UniformTypeIdentifiers

/// The main window: scenes, the mix on the water, and the sound library.
struct MacMainView: View {
    @Bindable var model: MacModel

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTargeted = false

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                app
                    .transition(.opacity)
            } else {
                MacWelcome(viewModel: model.player, isVisible: model.isWindowVisible) { model.finishWelcome() }
                    .toolbar(removing: .title)
                    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: hasCompletedOnboarding)
        .frame(minHeight: 580)
        .hushAnimates(while: model.isWindowVisible)
        .background {
            HushWindowVisibility(isVisible: $model.isWindowVisible) { window in
                guard let window else { return }
                model.mainWindow = window
                window.isMovableByWindowBackground = false
            }
        }
        .onAppear { model.openMainWindow = { openWindow(id: "main") } }
        .onChange(of: model.player.lastRemovedLayer?.id) { model.removedLayerChanged() }
        .alert(
            model.player.activeAlert?.title ?? "",
            isPresented: Binding(
                get: { model.player.activeAlert != nil },
                set: { if !$0 { model.player.dismissActiveAlert() } }
            ),
            presenting: model.player.activeAlert
        ) { _ in
            Button("OK") {}
        } message: { alert in
            Text(alert.message)
        }
    }

    private var app: some View {
        NavigationSplitView(columnVisibility: $model.sidebar) {
            MacSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 320)
        } detail: {
            MacStage(model: model, isVisible: model.isWindowVisible)
                .frame(minWidth: 460)
                .inspector(isPresented: $model.isLibraryShown) {
                    MacLibrary(model: model)
                        .inspectorColumnWidth(min: 230, ideal: 270, max: 360)
                }
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        // With no title, nothing else pushes it to the edge.
                        Spacer()
                        Button {
                            model.isLibraryShown.toggle()
                        } label: {
                            Label("Sounds", systemImage: "sidebar.trailing")
                        }
                        .help(model.isLibraryShown ? "Hide the sound library" : "Show the sound library")
                    }
                }
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .overlay { if isDropTargeted { dropHighlight } }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            receive(providers)
        }
        .fileImporter(
            isPresented: Binding(get: { model.filePicker != nil }, set: { if !$0 { model.filePicker = nil } }),
            allowedContentTypes: [.audio],
            allowsMultipleSelection: isPickingNewFiles
        ) { [picker = model.filePicker] result in
            model.filesPicked(result, for: picker)
        }
        .sheet(item: Binding(get: { model.currentImport }, set: { if $0 == nil, let file = model.currentImport { model.finishedImport(file) } })) { file in
            ImportSoundSheet(mode: .newImport(sourceURL: file.url), library: model.library) { model.imported($0) }
                .frame(width: 460, height: 600)
                // The next file in the queue is a new form, not this one
                // with another file's name in it.
                .id(file.id)
        }
        .sheet(isPresented: $model.isSaveSheetShown) {
            MacSaveSceneSheet(model: model)
        }
        .alert("Couldn't Use That File", isPresented: Binding(
            get: { model.fileError != nil }, set: { if !$0 { model.fileError = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.fileError ?? "")
        }
        .confirmationDialog(
            confirmationTitle,
            isPresented: Binding(get: { model.confirmation != nil }, set: { if !$0 { model.confirmation = nil } }),
            presenting: model.confirmation
        ) { confirmation in
            switch confirmation {
            case .delete: Button("Delete", role: .destructive) { model.confirm(confirmation) }
            case .reset: Button("Reset", role: .destructive) { model.confirm(confirmation) }
            }
        } message: { confirmation in
            switch confirmation {
            case .delete: Text("This can't be undone.")
            case .reset: Text("It goes back to its original name and sounds.")
            }
        }
    }

    private var isPickingNewFiles: Bool {
        if case .relink = model.filePicker { return false }
        return true
    }

    private var confirmationTitle: String {
        switch model.confirmation {
        case .delete(let entry): "Delete \u{201C}\(entry.preset.name)\u{201D}?"
        case .reset(let entry): "Reset \u{201C}\(entry.preset.name)\u{201D}?"
        case nil: ""
        }
    }

    private var dropHighlight: some View {
        RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous)
            .strokeBorder(HushPalette.accent, lineWidth: 3)
            .padding(10)
            .overlay {
                Label("Drop to import", systemImage: "square.and.arrow.down")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .hushGlass(in: Capsule())
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    /// Reading a dropped file as a URL is what extends the sandbox to it, so
    /// each one is loaded before anything looks at it.
    private func receive(_ providers: [NSItemProvider]) -> Bool {
        let files = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !files.isEmpty else { return false }
        Task { @MainActor in
            var urls: [URL] = []
            for provider in files {
                if let url = await provider.fileURL() { urls.append(url) }
            }
            model.importFiles(urls)
        }
        return true
    }
}

private extension NSItemProvider {
    func fileURL() async -> URL? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }
}
#endif
