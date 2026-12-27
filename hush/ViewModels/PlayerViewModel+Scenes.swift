import SwiftData
import SwiftUI

/// What both apps' screens need to say about, and do with, the loaded scene.
extension PlayerViewModel {
    /// The name over the mix.
    var currentTitle: String {
        if let currentPreset { return currentPreset.name }
        return activeSources.isEmpty ? "Choose a Scene" : "Custom Mix"
    }

    /// The loaded scene, when the mix has drifted from it and can be written
    /// back. Built-ins qualify too: the edit-save path stores the update as
    /// the scene's saved version.
    var updatableScene: Preset? {
        guard let currentPreset, isCurrentPresetModified else { return nil }
        return currentPreset
    }

    /// Writes the current mix back to the loaded scene. Returns false when
    /// the scene's record is gone, and saving as new is the only way to keep
    /// the mix.
    @discardableResult
    func updateCurrentScene(context: ModelContext) -> Bool {
        guard var preset = updatableScene else { return false }
        let sources = activeSources
        guard ScenePersistence.saveEdited(
            preset,
            sources: sources,
            renamedBuiltIns: BuiltInSceneStore.renamed(),
            context: context
        ) else { return false }
        // Assigned directly: reloading would restart playback.
        preset.sources = sources
        currentPreset = preset
        return true
    }

    /// Suggested name for a new scene, from what's in the mix.
    var suggestedSceneName: String {
        let names = activeSources.map(\.displayName)
        switch names.count {
        case 0: return "My Mix"
        case 1, 2: return names.joined(separator: " + ")
        default: return "\(names[0]) + \(names.count - 1) more"
        }
    }

    /// Icons a scene can be saved with.
    static let sceneIconChoices = [
        "star.fill", "heart.fill", "bolt.fill", "moon.fill", "leaf.fill",
        "flame.fill", "drop.fill", "brain.head.profile", "sparkles",
        "headphones", "music.note", "waveform.circle",
    ]
}
