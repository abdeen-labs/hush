#if os(macOS)
import Accessibility
import AppIntents
import AppKit
import Observation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import UserNotifications

enum MacPrefs {
    static let showsMenuBarExtra = "showsMenuBarExtra"
    static let libraryShown = "macLibraryShown"
}

/// A short-lived line over the transport: something happened, and maybe how
/// to take it back.
struct MacNotice: Identifiable {
    let id = UUID()
    let icon: String
    let message: String
    /// Set for a removed layer: the notice goes when its undo does.
    var isLayerRemoval = false
    var undo: (() -> Void)?
}

/// A scene change that can't be undone, waiting for a yes.
enum MacSceneConfirmation: Identifiable {
    case delete(MacSceneEntry)
    case reset(MacSceneEntry)

    var entry: MacSceneEntry {
        switch self {
        case .delete(let entry), .reset(let entry): return entry
        }
    }

    var id: UUID { entry.id }
}

/// What the Mac app's windows, menus and menu bar panel share: which panes
/// are open, what's being imported, and the actions they all offer.
@Observable
final class MacModel {
    /// Set once by `MacScenes`; the app delegate reaches the app through it.
    private(set) static var shared: MacModel?

    static func live(player: PlayerViewModel, library: UserSoundLibrary, context: ModelContext,
                     storageFailureMessage: String?) -> MacModel {
        if let shared { return shared }
        let model = MacModel(player: player, library: library, context: context)
        model.storageFailureMessage = storageFailureMessage
        shared = model
        return model
    }

    let player: PlayerViewModel
    let library: UserSoundLibrary
    let scenes: MacSceneStore
    let preview: SoundPreviewPlayer
    let recents: RecentSounds
    @ObservationIgnored private var storageFailureMessage: String?

    // Panes
    var sidebar: NavigationSplitViewVisibility = .automatic
    var isLibraryShown: Bool {
        didSet {
            UserDefaults.standard.set(isLibraryShown, forKey: MacPrefs.libraryShown)
            if !isLibraryShown { preview.stop() }
        }
    }
    /// Bumped by Search Sounds; the library focuses its field.
    private(set) var searchRequests = 0
    var isTimerShown = false
    var isSaveSheetShown = false
    var renamingSceneID: UUID?
    var confirmation: MacSceneConfirmation?
    var notice: MacNotice?

    // Files
    var filePicker: FilePicker?
    private(set) var importQueue: [ImportFile] = []
    var fileError: String?

    /// Opens (or brings forward) the main window. Set by whichever view
    /// shows first; works after the window has closed.
    @ObservationIgnored var openMainWindow: (() -> Void)?
    @ObservationIgnored weak var mainWindow: NSWindow? {
        didSet { if closesNextWindow, mainWindow != nil { closeWindowAtLaunch() } }
    }
    /// Opened at login: the window goes as soon as there is one.
    @ObservationIgnored private var closesNextWindow = false
    /// Whether the Edit menu's Undo holds a removed layer.
    @ObservationIgnored private var hasLayerUndo = false
    /// Whether any of the main window can be seen. The sea is still while
    /// it can't.
    var isWindowVisible = true
    @ObservationIgnored private var timerEndTask: Task<Void, Never>?

    init(player: PlayerViewModel, library: UserSoundLibrary, context: ModelContext,
         scenes: MacSceneStore? = nil, preview: SoundPreviewPlayer = SoundPreviewPlayer(),
         recents: RecentSounds = RecentSounds()) {
        self.player = player
        self.library = library
        self.scenes = scenes ?? MacSceneStore(context: context)
        self.preview = preview
        self.recents = recents
        isLibraryShown = UserDefaults.standard.bool(forKey: MacPrefs.libraryShown)
    }

    // MARK: - App lifecycle

    /// What iOS does when ContentView appears, done once at launch because a
    /// Mac app can run with no window.
    func start(defaults: UserDefaults = .standard) {
        AudioEngine.shared.configureAudioSession()
        if let storageFailureMessage {
            player.storageFailureMessage = storageFailureMessage
            self.storageFailureMessage = nil
        }
        if defaults.bool(forKey: "hasCompletedOnboarding"), player.activeSources.isEmpty {
            // The last mix is waiting on the water; the setting decides
            // whether it also starts.
            if player.restoreLastSession() {
                if defaults.bool(forKey: "autoResumeLast") { player.play() }
            } else {
                loadFirstSceneWithoutPlaying()
            }
        }
        applyAppearance(defaults: defaults)
        watchTimerEnd()
    }

    func applyAppearance(defaults: UserDefaults = .standard) {
        let choice = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        // On the app, not a window: sheets, Settings and the menu bar panel
        // all follow.
        NSApplication.shared.appearance = switch choice {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func appDidBecomeActive() {
        player.handleScenePhaseChange(.active)
    }

    func appDidResignActive() {
        player.handleScenePhaseChange(.background)
        HushShortcuts.updateAppShortcutParameters()
        Task { await settleTimerAnnouncer() }
    }

    func appWillTerminate() {
        // The sound ends with the app, so the timer (and its notification)
        // has nothing left to end.
        player.stopTimer()
        player.saveLastSession()
        try? scenes.context.save()
    }

    // MARK: - Timer end

    /// Exactly one thing announces the end of a timer: Hush's own chime, or
    /// the notification when another app is in front. With notifications off
    /// there'd be nothing, so then the chime plays anyway.
    nonisolated static func phase(isAppActive: Bool, notificationsAllowed: Bool) -> ScenePhase {
        isAppActive || !notificationsAllowed ? .active : .background
    }

    private func settleTimerAnnouncer() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let allowed = settings.authorizationStatus == .authorized && settings.soundSetting == .enabled
        player.handleScenePhaseChange(Self.phase(isAppActive: NSApplication.shared.isActive, notificationsAllowed: allowed))
    }

    /// Decides again just before a timer ends, because permission may have
    /// changed since it started.
    private func watchTimerEnd() {
        let endDate = withObservationTracking {
            player.timerState.endDate
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.watchTimerEnd() }
        }
        timerEndTask?.cancel()
        guard let endDate else { return }
        timerEndTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, endDate.timeIntervalSinceNow - 2)))
            guard !Task.isCancelled else { return }
            await self?.settleTimerAnnouncer()
        }
    }

    // MARK: - Windows and panes

    /// SwiftUI opens the window by itself and reports it only after the app
    /// has finished launching, so it may not be here to close yet.
    func closeWindowAtLaunch() {
        closesNextWindow = mainWindow == nil
        mainWindow?.close()
    }

    /// For menu commands, which work with every window closed.
    func showMainWindow() {
        closesNextWindow = false
        if let mainWindow, mainWindow.isVisible || mainWindow.isMiniaturized {
            mainWindow.deminiaturize(nil)
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
        NSApplication.shared.activate()
    }

    func searchSounds() {
        showMainWindow()
        isLibraryShown = true
        searchRequests += 1
    }

    func toggleLibrary() {
        showMainWindow()
        isLibraryShown.toggle()
    }

    func showTimer() {
        showMainWindow()
        isTimerShown = true
    }

    // MARK: - Scenes

    func play(_ preset: Preset) {
        player.loadPreset(preset)
    }

    func loadFirstSceneWithoutPlaying() {
        guard let first = scenes.entries.first?.preset ?? Preset.builtIn.first else { return }
        player.replaceActiveSources(with: first.sources, preset: first, animated: false)
    }

    func finishWelcome() {
        // The menu bar panel or a shortcut may have started something already.
        if player.activeSources.isEmpty { loadFirstSceneWithoutPlaying() }
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        // A beat after the main view appears, so the first thing it does is
        // raise the moon.
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            if !player.isPlaying { player.play() }
        }
    }

    /// The loaded scene isn't in the list: it was played from a link.
    var isSceneUnlisted: Bool {
        player.currentPreset.map { scenes.entry($0.id) == nil } ?? false
    }

    /// Nothing saved holds this mix yet.
    var needsNewScene: Bool {
        !player.activeSources.isEmpty && (player.currentPreset == nil || isSceneUnlisted)
    }

    var canSaveChanges: Bool { player.updatableScene != nil || needsNewScene }

    /// Cmd-S: write back to the loaded scene, or name a new one.
    func save() {
        guard canSaveChanges else { return }
        guard !needsNewScene, let scene = player.updatableScene, player.updateCurrentScene(context: scenes.context) else {
            saveAsNewScene()
            return
        }
        try? scenes.context.save()
        scenes.refresh()
        post(MacNotice(icon: "checkmark", message: "Saved \(scene.name)"))
    }

    func saveAsNewScene() {
        guard !player.activeSources.isEmpty else { return }
        showMainWindow()
        isSaveSheetShown = true
    }

    func saveNewScene(name: String, icon: String) {
        player.saveCurrentAsPreset(name: name, icon: icon, context: scenes.context)
        try? scenes.context.save()
        scenes.refresh()
        post(MacNotice(icon: "checkmark", message: "Saved \(player.currentTitle)"))
    }

    /// Back to the loaded scene as saved. Keeps playing if it was playing.
    func discardChanges() {
        guard let scene = player.updatableScene else { return }
        swapMix(to: scenes.entry(scene.id)?.preset ?? scene)
    }

    private func swapMix(to preset: Preset) {
        if player.isPlaying {
            player.loadPreset(preset)
        } else {
            player.replaceActiveSources(with: preset.sources, preset: preset)
        }
    }

    func rename(_ id: UUID, to name: String) {
        renamingSceneID = nil
        guard let newName = scenes.rename(id, to: name) else { return }
        player.handlePresetRenamed(id: id, newName: newName)
    }

    func beginRenaming(_ id: UUID) {
        showMainWindow()
        sidebar = .all
        renamingSceneID = id
    }

    func hide(_ entry: MacSceneEntry) {
        let wasLoaded = player.currentPreset?.id == entry.id
        scenes.hide(entry.id)
        player.handlePresetDeleted(entry.preset)
        let undo: () -> Void = { [weak self] in
            guard let self else { return }
            scenes.show(entry.id)
            // Hiding the loaded scene left a custom mix; give it its name back.
            if wasLoaded, player.currentPreset == nil { player.currentPreset = entry.preset }
        }
        registerUndo("Hide \(entry.preset.name)", undo)
        post(MacNotice(icon: "eye.slash", message: "Hid \(entry.preset.name)", undo: undo))
    }

    func confirm(_ confirmation: MacSceneConfirmation) {
        switch confirmation {
        case .delete(let entry):
            scenes.delete(entry.id)
            player.handlePresetDeleted(entry.preset)
        case .reset(let entry):
            guard let original = scenes.reset(entry.id) else { return }
            if player.currentPreset?.id == original.id { swapMix(to: original) }
        }
    }

    func resetSceneNames() {
        for original in scenes.resetNames() {
            player.handlePresetRenamed(id: original.id, newName: original.name)
        }
    }

    // MARK: - Layers

    var isMixFull: Bool { player.activeSources.count >= AudioConstants.maxSimultaneousSources }

    /// The library's click: in goes a sound, or out it comes.
    func toggle(_ sound: PickerSound) {
        if let source = player.activeSources.first(where: { sound.isActive(in: [$0]) }) {
            preview.stop()
            player.removeSource(source)
        } else if !isMixFull {
            add(sound)
        }
    }

    func add(_ sound: PickerSound) {
        SoundPicking.add(sound, preview: preview, recents: recents,
                         onSelect: { player.addSource($0) },
                         onSelectAsset: { player.addAsset($0) })
    }

    /// Runs whenever the last removed layer changes, however it was removed.
    /// Only the latest removal can come back, so older undos leave the menu.
    func removedLayerChanged() {
        if hasLayerUndo {
            // Everything, not just this target's actions: those would leave
            // an empty group behind, and an Undo item that does nothing.
            mainWindow?.undoManager?.removeAllActions()
            hasLayerUndo = false
        }
        guard let removed = player.lastRemovedLayer else {
            if notice?.isLayerRemoval == true { notice = nil }
            return
        }
        let name = removed.source.displayName
        if let manager = mainWindow?.undoManager {
            manager.registerUndo(withTarget: player) { player in
                MainActor.assumeIsolated { _ = player.undoRemoveLayer() }
            }
            manager.setActionName("Remove \(name)")
            hasLayerUndo = true
        }
        post(MacNotice(icon: "minus.circle", message: "Removed \(name)", isLayerRemoval: true) { [weak self] in
            self?.player.undoRemoveLayer()
        })
    }

    private func registerUndo(_ name: String, _ action: @escaping () -> Void) {
        guard let manager = mainWindow?.undoManager else { return }
        manager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                action()
                model.notice = nil
            }
        }
        manager.setActionName(name)
    }

    func post(_ notice: MacNotice) {
        self.notice = notice
        AccessibilityNotification.Announcement(
            notice.undo == nil ? notice.message : "\(notice.message). Undo with Command Z."
        ).post()
    }

    // MARK: - Files

    enum FilePicker {
        case importNew
        case relink(UserSoundAsset)
    }

    struct ImportFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    var currentImport: ImportFile? { importQueue.first }

    func chooseFilesToImport() {
        showMainWindow()
        filePicker = .importNew
    }

    func relink(_ asset: UserSoundAsset) {
        filePicker = .relink(asset)
    }

    /// Audio files wait their turn in the import sheet; anything else is
    /// named in one message.
    func importFiles(_ urls: [URL]) {
        let (audio, other) = Self.sortImports(urls)
        importQueue += audio.map(ImportFile.init)
        if !other.isEmpty {
            let names = other.map(\.lastPathComponent).formatted(.list(type: .and))
            fileError = "Hush can only import audio files. Skipped \(names)."
        }
    }

    nonisolated static func sortImports(_ urls: [URL]) -> (audio: [URL], other: [URL]) {
        let audio = urls.filter { url in
            url.isFileURL && UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) == true
        }
        return (audio, urls.filter { !audio.contains($0) })
    }

    func finishedImport(_ file: ImportFile) {
        importQueue.removeAll { $0.id == file.id }
    }

    /// A new import joins the mix when there's room.
    func imported(_ record: UserSoundAsset) {
        guard !isMixFull, let asset = library.asset(withID: record.assetID),
              !PickerSound.asset(asset).isActive(in: player.activeSources) else { return }
        add(.asset(asset))
    }

    func filesPicked(_ result: Result<[URL], Error>, for picker: FilePicker?) {
        switch result {
        case .failure(let error):
            fileError = error.localizedDescription
        case .success(let urls):
            switch picker {
            case .relink(let asset): if let url = urls.first { relink(asset, to: url) }
            default: importFiles(urls)
            }
        }
    }

    private func relink(_ asset: UserSoundAsset, to url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try library.relink(asset, to: url)
            player.handleUserAssetRelinked(assetID: asset.assetID)
        } catch {
            fileError = (error as? UserSoundImportError)?.errorDescription ?? "Couldn't relink this file."
        }
    }

    func deleteImport(_ asset: UserSoundAsset) {
        // Read first: the record is gone after the delete.
        let assetID = asset.assetID
        preview.stop()
        library.delete(asset)
        player.handleUserAssetDeleted(assetID: assetID)
    }

    /// The library record behind a layer, when its file has gone missing.
    func missingImport(for source: SoundSource) -> UserSoundAsset? {
        guard let id = source.assetID, let uuid = UserSoundAsset.uuid(fromAssetID: id),
              let record = library.assetsByID[uuid], record.isMissing else { return nil }
        return record
    }

    // MARK: - Reset

    /// Erases scenes, imports and preferences, and goes back to the welcome.
    func resetEverything() {
        preview.stop()
        player.clearSession()
        for preset in (try? scenes.context.fetch(FetchDescriptor<SavedPreset>())) ?? [] {
            scenes.context.delete(preset)
        }
        try? scenes.context.save()
        library.resetAll()
        // Stray files from a half-finished import have no record to delete.
        let directory = UserSoundLibrary.defaultStorageDirectory()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        // Written out: removing the domain doesn't refresh @AppStorage.
        UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")
        recents.clear()
        mainWindow?.undoManager?.removeAllActions()
        player.isDriftEnabled = false
        isLibraryShown = false
        notice = nil
        importQueue = []
        scenes.refresh()
        applyAppearance()
        showMainWindow()
    }
}
#endif
