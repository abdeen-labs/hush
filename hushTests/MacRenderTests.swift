#if os(macOS)
import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import hush

/// Draws the Mac app's real views in off-screen windows and attaches the
/// pictures. For looking at, so it only runs when asked: `HUSH_RENDER=1`
/// (from xcodebuild, `TEST_RUNNER_HUSH_RENDER=1`).
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["HUSH_RENDER"] != nil))
struct MacRenderTests {
    private typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    /// The window server's own picture of one of our windows, shader and
    /// glass included. An app may always read its own windows, so this never
    /// asks for permission. Looked up by name: newer SDKs hide it.
    private static func capture(_ window: NSWindow) -> CGImage? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let create = unsafeBitCast(symbol, to: WindowImage.self)
        // Including this window only, best resolution, without its shadow.
        return create(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
    }

    private final class OffscreenWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
        override var canBecomeKey: Bool { true }
        /// Really in front, as in the App Store pictures. Otherwise drawn
        /// nearly like it, without taking the front from anyone: the window
        /// buttons and the toolbar still look inactive.
        var takesFocus = false
        override var isKeyWindow: Bool { takesFocus ? super.isKeyWindow : true }
        override var isMainWindow: Bool { takesFocus ? super.isMainWindow : true }
    }

    private final class Leftovers {
        let suite: String
        let directory: URL
        init(suite: String, directory: URL) { (self.suite, self.directory) = (suite, directory) }
        deinit {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
            let plist = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Preferences/\(suite).plist")
            try? FileManager.default.removeItem(at: plist)
        }
    }

    private struct Stage {
        let leftovers: Leftovers
        let model: MacModel
        let library: UserSoundLibrary
        let container: ModelContainer
        let defaults: UserDefaults
    }

    private func makeStage() throws -> Stage {
        let schema = Schema([SavedPreset.self, UserSoundAsset.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = UserSoundLibrary(modelContext: container.mainContext, storageDirectory: directory)
        let suite = "hush.render.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(true, forKey: "hasCompletedOnboarding")
        let player = PlayerViewModel()
        let model = MacModel(
            player: player, library: library, context: container.mainContext,
            scenes: MacSceneStore(context: container.mainContext, defaults: defaults),
            recents: RecentSounds(defaults: defaults)
        )
        return Stage(leftovers: Leftovers(suite: suite, directory: directory), model: model, library: library, container: container, defaults: defaults)
    }

    private func shoot(
        _ name: String, _ view: some View, stage: Stage, size: CGSize?, dark: Bool, titled: Bool = true,
        focused: Bool = false, settle: Double = 2.2, then: ((NSWindow) async throws -> Void)? = nil
    ) async throws {
        let controller = NSHostingController(rootView: view
            .environment(stage.library)
            .modelContainer(stage.container)
            .defaultAppStorage(stage.defaults))
        controller.sceneBridgingOptions = titled ? [.toolbars, .title] : []
        let window = OffscreenWindow(contentViewController: controller)
        window.isReleasedWhenClosed = false
        window.styleMask = titled ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if let size { window.setContentSize(size) }
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        window.takesFocus = focused
        if focused {
            try await Self.comeToFront()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderBack(nil)
        }
        defer { window.close() }
        try await Task.sleep(for: .seconds(settle))
        if let then { try await then(window); try await Task.sleep(for: .seconds(1.2)) }
        if focused {
            // Opening the app again also brings up its own window, after ours.
            for _ in 0..<8 {
                try await Self.comeToFront()
                window.makeKeyAndOrderFront(nil)
                try await Task.sleep(for: .seconds(0.5))
                if window.isKeyWindow, window.isMainWindow { break }
            }
            let state = "active \(NSApplication.shared.isActive), key \(window.isKeyWindow), main \(window.isMainWindow)"
            try #require(NSApplication.shared.isActive && window.isKeyWindow && window.isMainWindow, "\(name) lost focus: \(state)")
        }
        let image = try #require(Self.capture(window), "no picture of \(name)")
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        Attachment.record(png, named: "\(name).png")
        for child in (window.childWindows ?? []) + window.sheets {
            if let image = Self.capture(child), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                Attachment.record(png, named: "\(name)-child.png")
            }
        }
    }

    /// An app started from Xcode's tools can't bring itself forward. Opening
    /// it again, as from the Dock, can.
    private static func comeToFront() async throws {
        guard !NSApplication.shared.isActive else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
        for _ in 0..<50 where !NSApplication.shared.isActive { try await Task.sleep(for: .seconds(0.1)) }
        try #require(NSApplication.shared.isActive, "Hush couldn't come to the front")
    }

    /// Share of its time the main thread spends working, over two seconds.
    /// Not the whole process: the sound has its own threads and carries on.
    private static func load() async throws -> Double {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        try await Task.sleep(for: .seconds(2))
        return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 2e9
    }

    private func mix(_ name: String) throws -> Preset {
        try #require(Preset.builtIn.first { $0.name == name })
    }

    @Test(arguments: [true, false]) func mainWindow(dark: Bool) async throws {
        let stage = try makeStage()
        let model = stage.model
        let look = dark ? "dark" : "light"
        let preset = try mix("Rainy Day")
        model.player.replaceActiveSources(with: preset.sources, preset: preset, animated: false)
        model.player.isPlaying = true
        try await shoot("window-\(look)", MacMainView(model: model), stage: stage, size: CGSize(width: 1080, height: 700), dark: dark)
        let shop = try mix("Coffee Shop")
        model.player.replaceActiveSources(with: shop.sources, preset: shop, animated: false)
        model.isLibraryShown = true
        try await shoot("library-\(look)", MacMainView(model: model), stage: stage, size: CGSize(width: 1240, height: 760), dark: dark)
        model.isLibraryShown = false
    }

    /// The captures behind the App Store pictures, named as
    /// `AppStore/render_screenshots.py` expects them. Takes the focus while it
    /// runs, and gives it back.
    @Test func storeShots() async throws {
        let front = NSWorkspace.shared.frontmostApplication
        defer { front?.activate() }
        let stage = try makeStage()
        let model = stage.model
        let player = model.player
        let size = CGSize(width: 1020, height: 640)
        func load(_ name: String) throws {
            let preset = try mix(name)
            player.replaceActiveSources(with: preset.sources, preset: preset, animated: false)
            player.isPlaying = true
            player.activeWarning = nil
        }
        try load("Rainy Day")
        try await shoot("store-window", MacMainView(model: model), stage: stage, size: size, dark: true, focused: true)
        try load("Coffee Shop")
        model.isLibraryShown = true
        try await shoot("store-library", MacMainView(model: model), stage: stage, size: CGSize(width: 1180, height: 740), dark: true, focused: true)
        model.isLibraryShown = false
        try load("Forest")
        try await shoot("store-panel", MacMenuBarPanel(model: model), stage: stage, size: nil, dark: true, titled: false)
        try load("Lagoon")
        player.timerState.start(duration: 2700, now: .now.addingTimeInterval(-1210))
        player.timerState.syncRemaining()
        try await shoot("store-timer", MacMainView(model: model), stage: stage, size: size, dark: true, focused: true)
        player.timerState.clear()
        try load("Calm")
        try await shoot("store-light", MacMainView(model: model), stage: stage, size: size, dark: false, focused: true)

        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 144, pixelsHigh: 144, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        MacMenuBarIcon.playing.draw(in: NSRect(x: 0, y: 0, width: 144, height: 144))
        NSGraphicsContext.restoreGraphicsState()
        Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "store-icon.png")
    }

    @Test(arguments: [true, false]) func panel(dark: Bool) async throws {
        let stage = try makeStage()
        let preset = try mix("Forest")
        stage.model.player.replaceActiveSources(with: preset.sources, preset: preset, animated: false)
        stage.model.player.isPlaying = true
        try await shoot("panel-\(dark ? "dark" : "light")", MacMenuBarPanel(model: stage.model), stage: stage, size: nil, dark: dark, titled: false)
    }

    /// Fullest and tightest: six layers, an edited scene, a running timer.
    @Test(arguments: [("small", 760.0, 580.0), ("medium", 1080.0, 620.0), ("full", 1728.0, 1080.0)])
    func sixLayers(name: String, width: Double, height: Double) async throws {
        let stage = try makeStage()
        let player = stage.model.player
        let preset = try mix("Deep Work")
        player.replaceActiveSources(with: preset.sources, preset: preset, animated: false)
        for type in [SoundType.drone, .speechMasking] { player.addSource(type) }
        for id in ["moodist.rain.window", "moodist.places.cafe"] { player.addAsset(try #require(SoundAssetRegistry.asset(withID: id))) }
        player.isPlaying = true
        player.timerState.start(duration: 1500, now: .now.addingTimeInterval(-900))
        player.timerState.syncRemaining()
        player.activeWarning = nil
        try await shoot("six-\(name)", MacMainView(model: stage.model), stage: stage, size: CGSize(width: width, height: height), dark: name != "medium")
        player.timerState.clear()
    }

    /// The states that are easy to forget: nothing in the mix, paused, a
    /// lost import, a notice, and the sheets where they really appear.
    @Test func otherStates() async throws {
        let stage = try makeStage()
        let model = stage.model
        let player = model.player
        let size = CGSize(width: 1080, height: 700)
        try await shoot("state-empty", MacMainView(model: model), stage: stage, size: size, dark: false)

        let file = try #require(SoundAssetRegistry.asset(withID: "moodist.rain.light")?.resolvedURL)
        let storm = try mix("Storm")
        player.replaceActiveSources(with: storm.sources, preset: storm, animated: false)
        let record = try stage.library.importSound(from: file, displayName: "Porch at Night", category: .rain)
        model.imported(record)
        try FileManager.default.removeItem(at: stage.library.url(for: record))
        stage.library.verify()
        player.removeSource(player.activeSources[0])
        model.removedLayerChanged()
        try await shoot("state-missing", MacMainView(model: model), stage: stage, size: size, dark: true)

        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Rain on the porch.mp3")
        try? FileManager.default.copyItem(at: file, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        try await shoot("sheet-import", MacMainView(model: model), stage: stage, size: size, dark: true, then: { _ in model.importFiles([copy]) })
        if let file = model.currentImport { model.finishedImport(file) }
        try await shoot("popover-timer", MacMainView(model: model), stage: stage, size: size, dark: false, then: { _ in model.isTimerShown = true })
        model.isTimerShown = false
    }

    /// Every mood, both ways, small enough to compare side by side.
    @Test(arguments: [true, false]) func moods(dark: Bool) async throws {
        let stage = try makeStage()
        for preset in Preset.builtIn {
            stage.model.player.replaceActiveSources(with: preset.sources, preset: preset, animated: false)
            stage.model.player.isPlaying = true
            try await shoot("mood-\(dark ? "dark" : "light")-\(preset.name)", MacMainView(model: stage.model), stage: stage, size: CGSize(width: 900, height: 632), dark: dark, settle: 1.6)
        }
    }

    @Test(arguments: [true, false]) func welcome(dark: Bool) async throws {
        let stage = try makeStage()
        stage.defaults.set(false, forKey: "hasCompletedOnboarding")
        try await shoot("welcome-\(dark ? "dark" : "light")", MacMainView(model: stage.model), stage: stage, size: CGSize(width: 1080, height: 700), dark: dark)
    }

    @Test func settings() async throws {
        let stage = try makeStage()
        let model = stage.model
        try await shoot("settings-general", MacGeneralSettings(model: model).frame(width: 500), stage: stage, size: nil, dark: false, settle: 0.8)
        try await shoot("settings-sound", MacSoundSettings(model: model).frame(width: 500), stage: stage, size: nil, dark: true, settle: 0.8)
        try await shoot("settings-imports", MacImportSettings(model: model).frame(width: 500), stage: stage, size: nil, dark: false, settle: 0.8)
        try await shoot("settings-advanced", MacAdvancedSettings(model: model).frame(width: 500), stage: stage, size: nil, dark: true, settle: 0.8)
        try await shoot("settings-about", MacAboutSettings().frame(width: 500), stage: stage, size: nil, dark: false, settle: 0.8)
        try await shoot("settings", MacSettingsView(model: model), stage: stage, size: nil, dark: true, settle: 0.8)
    }

    @Test func smallPieces() async throws {
        let stage = try makeStage()
        let player = stage.model.player
        let preset = try mix("Cozy")
        player.replaceActiveSources(with: preset.sources, preset: nil, animated: false)
        try await shoot("save", MacSaveSceneSheet(model: stage.model), stage: stage, size: nil, dark: true, settle: 0.8)
        let file = try #require(SoundAssetRegistry.asset(withID: "moodist.rain.light")?.resolvedURL)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("Rain on the porch.mp3")
        try? FileManager.default.copyItem(at: file, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        try await shoot("import", ImportSoundSheet(mode: .newImport(sourceURL: copy), library: stage.library).frame(width: 460, height: 600), stage: stage, size: nil, dark: true, settle: 0.8)
        try await shoot("timer-idle", MacTimerPanel(player: player), stage: stage, size: nil, dark: true, settle: 0.6)
        player.timerState.start(duration: 1500)
        try await shoot("timer-running", MacTimerPanel(player: player), stage: stage, size: nil, dark: false, settle: 0.6)
        player.timerState.clear()
        for type in [SoundType.drone, .binauralBeats, .speechMasking, .rainfall] {
            var source = SoundSource(type: type, binauralRange: .beta, toneFrequency: 432)
            source.maskingStrength = 0.5
            try await shoot("layer-\(type.rawValue)", MacLayerSettings(player: player, source: source), stage: stage, size: nil, dark: type != .binauralBeats, settle: 0.5)
        }
    }

    /// Playing with no window in sight costs nothing, even as the menu bar,
    /// media keys and timer go on changing the mix behind it.
    @Test func hiddenWindowsRest() async throws {
        let stage = try makeStage()
        let model = stage.model
        let rainy = try mix("Rainy Day")
        model.player.replaceActiveSources(with: rainy.sources, preset: rainy, animated: false)
        model.player.isPlaying = true
        try await shoot("rest-panel", MacMenuBarPanel(model: model), stage: stage, size: nil, dark: true, titled: false)
        try await shoot("rest-main", MacMainView(model: model), stage: stage, size: CGSize(width: 900, height: 632), dark: true)
        let cozy = try mix("Cozy")
        let calm = try mix("Calm")
        let steps: [(String, () -> Void)] = [
            ("nothing", {}),
            ("a new scene", { model.play(cozy) }),
            ("a new layer", { model.player.addSource(.drone) }),
            ("stopping", { model.player.stop() }),
            ("the library", { model.isLibraryShown = true }),
            ("closing halfway through a scene change", {
                model.isWindowVisible = true
                Task {
                    try? await Task.sleep(for: .seconds(0.3))
                    model.play(calm)
                    model.player.addSource(.drone)
                    try? await Task.sleep(for: .seconds(0.2))
                    model.isWindowVisible = false
                }
            }),
        ]
        for (name, change) in steps {
            change()
            try await Task.sleep(for: .seconds(2))
            let load = try await Self.load()
            #expect(load < 0.03, "\(name): \(load)")
        }
        model.isLibraryShown = false
    }

    /// The app's own windows, not copies: the main window, Settings, and what
    /// happens when the window closes and the Dock icon is clicked.
    @Test func realWindows() async throws {
        let before = UserDefaults.standard.object(forKey: "hasCompletedOnboarding")
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        defer {
            if let before { UserDefaults.standard.set(before, forKey: "hasCompletedOnboarding") } else { UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding") }
        }
        let model = try #require(MacModel.shared)
        let main = try #require(model.mainWindow)
        try await Task.sleep(for: .seconds(2))
        func attach(_ window: NSWindow, _ name: String) throws {
            let image = try #require(Self.capture(window))
            Attachment.record(try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])), named: "\(name).png")
        }
        try attach(main, "real-main")
        #expect(main.contentMinSize.width > 0)

        main.close()
        try await Task.sleep(for: .seconds(0.5))
        #expect(!main.isVisible)
        #expect(!model.isWindowVisible)
        _ = NSApplication.shared.delegate?.applicationShouldHandleReopen?(NSApplication.shared, hasVisibleWindows: false)
        try await Task.sleep(for: .seconds(1))
        #expect(model.mainWindow?.isVisible == true)

        let settings = try #require(NSApplication.shared.mainMenu?.items.first?.submenu?.items.first { $0.keyEquivalent == "," })
        _ = NSApplication.shared.sendAction(try #require(settings.action), to: settings.target, from: settings)
        try await Task.sleep(for: .seconds(1.5))
        let window = try #require(NSApplication.shared.windows.first { $0.isVisible && $0 !== model.mainWindow && $0.styleMask.contains(.titled) })
        try attach(window, "real-settings")
        let toolbar = window.toolbar?.items ?? []
        for item in toolbar where item.action != nil {
            _ = NSApplication.shared.sendAction(item.action!, to: item.target, from: item)
            try await Task.sleep(for: .seconds(0.8))
            try attach(window, "real-settings-\(item.label)")
        }
        window.close()
    }

    @Test func menuBarIcon() throws {
        for (name, icon) in [("icon-playing", MacMenuBarIcon.playing), ("icon-paused", MacMenuBarIcon.paused)] {
            let side = 360
            let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: side, height: side).fill()
            icon.draw(in: NSRect(x: 0, y: 0, width: 324, height: 324))
            icon.draw(in: NSRect(x: 330, y: 330, width: 18, height: 18))
            NSGraphicsContext.restoreGraphicsState()
            Attachment.record(try #require(rep.representation(using: .png, properties: [:])), named: "\(name).png")
        }
    }
}
#endif
