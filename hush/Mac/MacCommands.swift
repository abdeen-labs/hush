#if os(macOS)
import SwiftUI

/// The menu bar menus. Their contents are views, so titles and enabled
/// states follow the player as it changes.
struct MacCommands: Commands {
    let model: MacModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) { MacFileMenu(model: model) }
        // Before, not replacing: the system's Close (⌘W) is in this group.
        CommandGroup(before: .saveItem) { MacSaveMenu(model: model) }
        CommandGroup(replacing: .importExport) {}
        CommandGroup(replacing: .printItem) {}
        CommandGroup(replacing: .textEditing) {
            Button("Search Sounds") { model.searchSounds() }
                .keyboardShortcut("f")
                .modifier(MacNeedsApp())
        }
        SidebarCommands()
        CommandGroup(after: .sidebar) { MacViewMenu(model: model) }
        CommandMenu("Playback") { MacPlaybackMenu(model: model) }
        CommandMenu("Scenes") { MacScenesMenu(model: model) }
        CommandGroup(before: .windowList) {
            // The way back to a closed window without leaving the keyboard.
            Button("Main Window") { model.showMainWindow() }
                .keyboardShortcut("0")
        }
        CommandGroup(replacing: .help) {
            Link("Hush on GitHub", destination: URL(string: "https://github.com/abdeen-labs/hush")!)
            Link("Privacy Policy", destination: URL(string: "https://abdeen.dev/hush/privacy")!)
        }
    }
}

/// Off until the welcome is done: there's no window to act on yet.
struct MacNeedsApp: ViewModifier {
    var isEnabled = true
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    func body(content: Content) -> some View {
        content.disabled(!hasCompletedOnboarding || !isEnabled)
    }
}

private struct MacFileMenu: View {
    let model: MacModel

    var body: some View {
        Button("Import Sounds\u{2026}") { model.chooseFilesToImport() }
            .keyboardShortcut("o")
            .modifier(MacNeedsApp())
    }
}

private struct MacSaveMenu: View {
    let model: MacModel

    var body: some View {
        // Reads like any document: Save writes to the scene that's open (or
        // names a new one), Save As always makes another.
        Button(saveTitle) { model.save() }
            .keyboardShortcut("s")
            .modifier(MacNeedsApp(isEnabled: model.canSaveChanges))
        Button("Save as New Scene\u{2026}") { model.saveAsNewScene() }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .modifier(MacNeedsApp(isEnabled: !model.player.activeSources.isEmpty))
        Divider()
        SceneShareLink(currentMixOf: model.player)
    }

    private var saveTitle: String {
        guard let scene = model.player.currentPreset, !model.isSceneUnlisted else { return "Save Scene\u{2026}" }
        return "Save Changes to \u{201C}\(scene.name)\u{201D}"
    }
}

private struct MacViewMenu: View {
    let model: MacModel

    var body: some View {
        Button(model.isLibraryShown ? "Hide Sound Library" : "Show Sound Library") { model.toggleLibrary() }
            .keyboardShortcut("i")
            .modifier(MacNeedsApp())
        Divider()
    }
}

private struct MacPlaybackMenu: View {
    let model: MacModel

    private var player: PlayerViewModel { model.player }

    var body: some View {
        Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayback() }
            .keyboardShortcut(.space, modifiers: [])
            .modifier(MacNeedsApp(isEnabled: !player.activeSources.isEmpty))
        Button("Next Scene") { player.cyclePreset(forward: true) }
            .keyboardShortcut("]")
            .modifier(MacNeedsApp())
        Button("Previous Scene") { player.cyclePreset(forward: false) }
            .keyboardShortcut("[")
            .modifier(MacNeedsApp())
        Button("Random Mix") { player.randomMix() }
            .keyboardShortcut("r")
            .modifier(MacNeedsApp())

        Divider()

        Toggle("Drift", isOn: Binding(get: { player.isDriftEnabled }, set: { player.isDriftEnabled = $0 }))
            .keyboardShortcut("d")

        Divider()

        Button("Set Timer\u{2026}") { model.showTimer() }
            .keyboardShortcut("t")
            .modifier(MacNeedsApp())
        Button("Stop Timer") { player.stopTimer() }
            .disabled(!player.timerState.isRunning)
    }
}

struct MacScenesMenu: View {
    let model: MacModel

    var body: some View {
        ForEach(Array(model.scenes.entries.enumerated()), id: \.element.id) { index, entry in
            Toggle(entry.preset.name, isOn: Binding(
                get: { model.player.currentPreset?.id == entry.id },
                set: { _ in model.play(entry.preset) }
            ))
            .keyboardShortcut(Self.shortcut(at: index))
            .modifier(MacNeedsApp())
        }

        if let current = model.scenes.entry(model.player.currentPreset?.id) {
            Divider()
            Menu("\u{201C}\(current.preset.name)\u{201D}") {
                MacSceneActions(model: model, entry: current)
            }
        }
    }

    static func shortcut(at index: Int) -> KeyboardShortcut? {
        guard index < 9, let key = "\(index + 1)".first else { return nil }
        return KeyboardShortcut(KeyEquivalent(key))
    }
}
#endif
