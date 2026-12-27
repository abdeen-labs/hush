#if os(macOS)
import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import hush

@MainActor
private struct Fixture {
    let model: MacModel
    let player: PlayerViewModel
    let library: UserSoundLibrary
    let defaults: UserDefaults
    let container: ModelContainer
    let directory: URL

    init() throws {
        let schema = Schema([SavedPreset.self, UserSoundAsset.self])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mac-tests-\(UUID().uuidString)")
        library = UserSoundLibrary(modelContext: container.mainContext, storageDirectory: directory)
        // One name, emptied each time, so runs don't pile up files.
        let suite = "hush.mac-tests"
        defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        player = PlayerViewModel()
        player.bindModelContext(container.mainContext)
        model = MacModel(
            player: player, library: library, context: container.mainContext,
            scenes: MacSceneStore(context: container.mainContext, defaults: defaults),
            recents: RecentSounds(defaults: defaults)
        )
    }

    func load(_ name: String) throws -> Preset {
        let preset = try #require(model.scenes.entries.first { $0.preset.name == name }?.preset)
        player.replaceActiveSources(with: preset.sources, preset: preset, animated: false)
        return preset
    }
}

/// These share the player's saved session and timer keys with the app, so
/// they put back whatever was there.
@MainActor
private func preservingDefaults(_ body: () async throws -> Void) async rethrows {
    let keys = ["lastSessionSources", "timerEndDate", "timerDuration", "lastTimerDuration", "timerPlayChimeOnEnd",
                MacPrefs.libraryShown, "hasCompletedOnboarding", PrefsKey.beatSafetySeen]
    let before = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
    defer {
        for (key, value) in before {
            if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }
    try await body()
}

@MainActor
@Suite(.serialized)
struct MacSceneStoreTests {
    @Test func startsWithTheBuiltInsInOrder() throws {
        let fixture = try Fixture()
        let store = fixture.model.scenes
        #expect(store.entries.map(\.id) == Preset.builtIn.map(\.id))
        #expect(store.hidden.isEmpty)
    }

    @Test func hidingAndShowingABuiltIn() throws {
        let fixture = try Fixture()
        let store = fixture.model.scenes
        let first = store.entries[0]
        store.hide(first.id)
        #expect(!store.entries.contains { $0.id == first.id })
        #expect(store.hidden.map(\.id) == [first.id])
        store.show(first.id)
        #expect(store.entries.first?.id == first.id)
        #expect(store.hidden.isEmpty)
    }

    @Test func renamingTrimsAndTypingTheOriginalBackIsAReset() throws {
        let fixture = try Fixture()
        let store = fixture.model.scenes
        let focus = store.entries[0]
        #expect(store.rename(focus.id, to: "  Desk  ") == "Desk")
        #expect(store.entry(focus.id)?.preset.name == "Desk")
        #expect(store.entry(focus.id)?.canReset == true)
        #expect(store.rename(focus.id, to: "   ") == nil)
        #expect(store.rename(focus.id, to: focus.preset.name) == focus.preset.name)
        #expect(!store.hasRenamedBuiltIns)
        #expect(store.entry(focus.id)?.canReset == false)
    }

    @Test func orderFollowsDragsAndResets() throws {
        let fixture = try Fixture()
        let store = fixture.model.scenes
        let original = store.entries.map(\.id)
        store.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(store.entries.map(\.id).prefix(3) == [original[1], original[2], original[0]])
        store.move(original[0], by: -1)
        #expect(store.entries[1].id == original[0])
        #expect(store.hasCustomOrder)
        store.resetOrder()
        #expect(store.entries.map(\.id) == original)
    }

    @Test func aUserSceneCanBeDeletedButNotHiddenOrReset() async throws {
        try await preservingDefaults {
            let fixture = try Fixture()
            _ = try fixture.load("Storm")
            fixture.model.saveNewScene(name: "Harbor", icon: "drop.fill")
            let entry = try #require(fixture.model.scenes.entries.first { $0.preset.name == "Harbor" })
            #expect(entry.canDelete && !entry.canHide && !entry.canReset)
            #expect(fixture.player.currentPreset?.id == entry.id)
            fixture.model.confirm(.delete(entry))
            #expect(fixture.model.scenes.entry(entry.id) == nil)
            #expect(fixture.player.currentPreset == nil)
        }
    }

    @Test func savingOverABuiltInThenResettingBringsItBack() async throws {
        try await preservingDefaults {
            let fixture = try Fixture()
            let storm = try fixture.load("Storm")
            #expect(!fixture.model.canSaveChanges)
            fixture.player.updateVolume(for: fixture.player.activeSources[0], volume: 0.1)
            #expect(fixture.model.canSaveChanges)
            fixture.model.save()
            #expect(!fixture.model.canSaveChanges)
            let edited = try #require(fixture.model.scenes.entry(storm.id))
            #expect(edited.canReset && !edited.canHide && !edited.canDelete)

            fixture.model.confirm(.reset(edited))
            #expect(fixture.model.scenes.entry(storm.id)?.canReset == false)
            // It's the scene that's loaded, so the mix goes back too.
            #expect(SoundSource.mixesMatch(fixture.player.activeSources, storm.sources))
            #expect(fixture.player.currentPreset?.name == "Storm")
        }
    }

    @Test func discardingChangesRestoresTheScene() throws {
        let fixture = try Fixture()
        let storm = try fixture.load("Storm")
        fixture.player.updateVolume(for: fixture.player.activeSources[0], volume: 0)
        fixture.model.discardChanges()
        #expect(SoundSource.mixesMatch(fixture.player.activeSources, storm.sources))
        #expect(fixture.player.updatableScene == nil)
    }
}

@MainActor
@Suite(.serialized)
struct MacModelTests {
    @Test func theLibraryTogglesASoundAndStopsAtSix() throws {
        let fixture = try Fixture()
        let rain = PickerSound.asset(try #require(SoundAssetRegistry.asset(withID: "moodist.rain.heavy")))
        fixture.model.toggle(rain)
        #expect(rain.isActive(in: fixture.player.activeSources))
        fixture.model.toggle(rain)
        #expect(fixture.player.activeSources.isEmpty)

        for asset in SoundAssetRegistry.bundled.prefix(8) { fixture.model.toggle(.asset(asset)) }
        #expect(fixture.player.activeSources.count == AudioConstants.maxSimultaneousSources)
        #expect(fixture.model.isMixFull)
    }

    @Test func removingALayerCanBeUndoneFromTheEditMenu() throws {
        let fixture = try Fixture()
        let storm = try fixture.load("Storm")
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        fixture.model.mainWindow = window
        let undo = try #require(window.undoManager)
        /// Undo groups close with the event they belong to.
        func nextEvent() { RunLoop.main.run(until: .now + 0.02) }

        for _ in 0..<2 {
            fixture.player.removeSource(fixture.player.activeSources[0])
            fixture.model.removedLayerChanged()
            nextEvent()
        }
        #expect(undo.undoActionName == "Remove Thunder")
        undo.undo()
        #expect(fixture.player.activeSources.count == storm.sources.count - 1)
        fixture.model.removedLayerChanged()
        nextEvent()
        // Only the newest removal can come back, so nothing stale is left.
        #expect(!undo.canUndo)
        #expect(fixture.model.notice == nil)

        fixture.player.removeSource(fixture.player.activeSources[0])
        fixture.model.removedLayerChanged()
        nextEvent()
        #expect(undo.canUndo)
        _ = try fixture.load("Calm")
        fixture.model.removedLayerChanged()
        nextEvent()
        #expect(!undo.canUndo)
    }

    @Test func hidingTheLoadedSceneCanBeUndone() throws {
        let fixture = try Fixture()
        let storm = try fixture.load("Storm")
        let entry = try #require(fixture.model.scenes.entry(storm.id))
        fixture.model.hide(entry)
        #expect(fixture.model.scenes.hidden.map(\.id) == [storm.id])
        fixture.model.notice?.undo?()
        #expect(fixture.model.scenes.entry(storm.id) != nil)
        #expect(fixture.player.currentPreset?.id == storm.id)
    }

    @Test func aSceneFromALinkCanBeSaved() throws {
        let fixture = try Fixture()
        let linked = Preset(name: "Harbor", icon: "moon.fill", sources: [SoundSource(type: .rainfall)], isBuiltIn: false)
        fixture.player.replaceActiveSources(with: linked.sources, preset: linked, animated: false)
        #expect(fixture.model.needsNewScene && fixture.model.canSaveChanges)
        SceneLink.add(linked, to: fixture.model.scenes.context)
        fixture.model.scenes.refresh()
        #expect(!fixture.model.needsNewScene && !fixture.model.canSaveChanges)
    }

    @Test func aLoginLaunchClosesTheWindowOnceItArrives() throws {
        let fixture = try Fixture()
        fixture.model.closeWindowAtLaunch()
        let window = NSWindow(contentRect: .init(x: -4000, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.orderBack(nil)
        fixture.model.mainWindow = window
        #expect(!window.isVisible)
        // Only that once: opening it by hand keeps it open.
        window.orderBack(nil)
        fixture.model.mainWindow = window
        #expect(window.isVisible)
        window.close()
    }

    @Test func onlyAudioFilesAreQueuedForImport() throws {
        let fixture = try Fixture()
        fixture.model.importFiles(["a.mp3", "b.txt", "c.wav"].map { URL(fileURLWithPath: "/tmp/\($0)") })
        #expect(fixture.model.importQueue.map(\.url.lastPathComponent) == ["a.mp3", "c.wav"])
        #expect(fixture.model.fileError?.contains("b.txt") == true)
        fixture.model.finishedImport(try #require(fixture.model.currentImport))
        #expect(fixture.model.currentImport?.url.lastPathComponent == "c.wav")
    }

    @Test func aMissingImportRelinksAndReportsBadFiles() throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = try #require(SoundAssetRegistry.asset(withID: "moodist.rain.light")?.resolvedURL)
        let record = try fixture.library.importSound(from: source, displayName: "Mine", category: .rain)
        fixture.model.imported(record)
        let layer = try #require(fixture.player.activeSources.first)
        #expect(fixture.model.missingImport(for: layer) == nil)

        try FileManager.default.removeItem(at: fixture.library.url(for: record))
        fixture.library.verify()
        #expect(fixture.model.missingImport(for: layer)?.id == record.id)

        fixture.model.filesPicked(.success([URL(fileURLWithPath: "/nowhere.mp3")]), for: .relink(record))
        #expect(fixture.model.fileError != nil)
        fixture.model.fileError = nil
        fixture.model.filesPicked(.success([source]), for: .relink(record))
        #expect(fixture.model.fileError == nil)
        #expect(fixture.model.missingImport(for: layer) == nil)

        fixture.model.deleteImport(record)
        #expect(fixture.player.activeSources.isEmpty)
    }

    /// One announcement per timer: ours in front, the notification's behind,
    /// ours again when notifications are off.
    @Test func exactlyOneThingAnnouncesTheTimer() {
        #expect(MacModel.phase(isAppActive: true, notificationsAllowed: true) == .active)
        #expect(MacModel.phase(isAppActive: false, notificationsAllowed: true) == .background)
        #expect(MacModel.phase(isAppActive: false, notificationsAllowed: false) == .active)
    }

    @Test func quittingEndsTheTimerAndKeepsTheMix() async throws {
        try await preservingDefaults {
            let fixture = try Fixture()
            let storm = try fixture.load("Storm")
            fixture.player.timerState.start(duration: 600)
            fixture.model.appWillTerminate()
            #expect(!fixture.player.timerState.isRunning)
            #expect(UserDefaults.standard.object(forKey: "timerEndDate") == nil)

            let next = PlayerViewModel()
            next.bindModelContext(fixture.container.mainContext)
            #expect(next.restoreLastSession())
            #expect(next.currentPreset?.id == storm.id)
        }
    }

    @Test func launchingBringsBackTheLastMixPaused() async throws {
        try await preservingDefaults {
            UserDefaults.standard.removeObject(forKey: "lastSessionSources")
            let fixture = try Fixture()
            defer { fixture.model.applyAppearance() }
            // Before the welcome, nothing loads.
            fixture.model.start(defaults: fixture.defaults)
            #expect(fixture.player.activeSources.isEmpty)

            fixture.defaults.set(true, forKey: "hasCompletedOnboarding")
            fixture.model.start(defaults: fixture.defaults)
            #expect(fixture.player.currentPreset?.id == fixture.model.scenes.entries.first?.id)
            #expect(!fixture.player.isPlaying)

            let storm = try fixture.load("Storm")
            fixture.player.saveLastSession()
            let next = PlayerViewModel()
            next.bindModelContext(fixture.container.mainContext)
            let relaunched = MacModel(player: next, library: fixture.library, context: fixture.container.mainContext, scenes: fixture.model.scenes)
            relaunched.start(defaults: fixture.defaults)
            #expect(next.currentPreset?.id == storm.id)
            #expect(!next.isPlaying)
        }
    }

    @Test func scenesOneToNineGetShortcuts() {
        #expect(MacScenesMenu.shortcut(at: 0)?.key == "1")
        #expect(MacScenesMenu.shortcut(at: 8)?.key == "9")
        #expect(MacScenesMenu.shortcut(at: 9) == nil)
    }
}

@MainActor
struct MacSpaceKeyTests {
    private func space(_ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49
        ))
    }

    @Test func spacesTypedInATextFieldStayThere() throws {
        let editor = NSTextView()
        #expect(MacSpaceKeyMonitor.textTaking(try space(), in: editor) === editor)
        #expect(MacSpaceKeyMonitor.textTaking(try space(.shift), in: editor) === editor)
        #expect(MacSpaceKeyMonitor.textTaking(try space(.command), in: editor) == nil)
        editor.isEditable = false
        #expect(MacSpaceKeyMonitor.textTaking(try space(), in: editor) == nil)
        #expect(MacSpaceKeyMonitor.textTaking(try space(), in: NSView()) == nil)
        #expect(MacSpaceKeyMonitor.textTaking(try space(), in: nil) == nil)
    }
}

struct MacStageLayoutTests {
    /// Every mix fits above the transport without scrolling, from the
    /// smallest window to a big display.
    @Test(arguments: [CGSize(width: 460, height: 580), CGSize(width: 840, height: 700), CGSize(width: 1500, height: 1080)], 1...6)
    func rowsFitBetweenTheTitleAndTheTransport(size: CGSize, rows: Int) {
        let layout = MacStageLayout.resolve(size: size, topInset: 52, rows: rows)
        let lines = CGFloat((rows + layout.columns - 1) / layout.columns)
        let top = size.height * layout.horizon + MacStageLayout.shore
        let bottom = top + lines * layout.rowHeight + (lines - 1) * MacStageLayout.spacing
        #expect(!layout.scrolls)
        #expect(bottom <= size.height - MacStageLayout.dockHeight + 0.5)
        #expect(size.height * layout.horizon >= 52 + MacStageLayout.titleHeight - 0.5)
        #expect(layout.blockWidth <= size.width - 64)
    }

    @Test func tooShortAWindowScrolls() {
        #expect(MacStageLayout.resolve(size: CGSize(width: 460, height: 420), topInset: 52, rows: 6).scrolls)
    }
}

/// The app these tests run in is the real one, so its real menus can be
/// checked: nothing twice, and the shortcuts people were promised.
@MainActor
struct MacMenuTests {
    private func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) }
    }

    @Test func menusHaveNoDuplicatesAndTheRightShortcuts() async throws {
        let main = try #require(NSApplication.shared.mainMenu)
        for top in main.items { top.submenu?.update() }
        let own = main.items.compactMap(\.submenu).filter { $0.title != "Services" }
        for menu in own {
            let titles = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden && !$0.isAlternate }.map(\.title)
            #expect(Set(titles).count == titles.count, "\(menu.title): \(titles)")
        }
        let all = own.flatMap(items).filter { !$0.isHidden && !$0.keyEquivalent.isEmpty }
        let shortcuts = Dictionary(grouping: all) { "\($0.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]).rawValue)-\($0.keyEquivalent)" }
        for (_, items) in shortcuts where items.count > 1 {
            Issue.record("Same shortcut: \(items.map(\.title))")
        }
        for (title, key) in [("Random Mix", "r"), ("Search Sounds", "f"), ("Set Timer\u{2026}", "t"), ("Import Sounds\u{2026}", "o"),
                             ("Next Scene", "]"), ("Previous Scene", "["), ("Drift", "d"), ("Close", "w")] {
            #expect(all.contains { $0.title == title && $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command }, "\(title)")
        }
        #expect(all.contains { $0.keyEquivalent == " " && $0.keyEquivalentModifierMask.isEmpty })
    }
}
#endif
