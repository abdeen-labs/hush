#if os(macOS)
import SwiftData
import SwiftUI

/// Every scene the Mac app shows.
struct MacScenes: Scene {
    private let model: MacModel
    @AppStorage(MacPrefs.showsMenuBarExtra) private var showsMenuBarExtra = true

    init(player: PlayerViewModel, library: UserSoundLibrary, context: ModelContext, storageFailureMessage: String?) {
        model = .live(player: player, library: library, context: context, storageFailureMessage: storageFailureMessage)
    }

    var body: some Scene {
        Window("Hush", id: "main") {
            MacMainView(model: model)
                .environment(model.library)
                .opensSceneLinks(in: model.player, onAdd: { model.scenes.refresh() })
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1080, height: 700)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .commands { MacCommands(model: model) }

        MenuBarExtra(isInserted: $showsMenuBarExtra) {
            MacMenuBarPanel(model: model)
                .environment(model.library)
        } label: {
            MacMenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            MacSettingsView(model: model)
                .environment(model.library)
        }
    }
}
#endif
