import AppIntents
import MediaIntents

// Siri's own vocabulary for audio, on iOS 27 and macOS 27: "play rain sounds"
// reaches Hush without a set phrase. Siri sends the words to `values(for:)`,
// picks one of the scenes it returns, and runs `PlayAmbientSoundIntent`.
//
// The shapes here (names, properties, cases) are fixed by Apple's audio
// schema. `PlaySceneIntent` stays as it is beside them, because people's
// shortcuts are built on it.

@available(iOS 27.0, macOS 27.0, *)
@AppEntity(schema: .audio.ambientSound)
struct AmbientSoundEntity {
    static let defaultQuery = AmbientSoundQuery()

    let id: UUID
    var title: String
    let icon: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", image: .init(systemName: icon))
    }

    @MainActor
    init(_ preset: Preset) {
        id = preset.id
        icon = preset.icon
        title = preset.name
    }
}

@available(iOS 27.0, macOS 27.0, *)
struct AmbientSoundQuery: EntityQuery {
    @Dependency private var player: PlayerViewModel

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [AmbientSoundEntity] {
        let scenes = player.resolvedScenes()
        return identifiers.compactMap { id in
            scenes.first { $0.id == id }.map(AmbientSoundEntity.init)
        }
    }
}

@available(iOS 27.0, macOS 27.0, *)
extension AmbientSoundQuery: IntentValueQuery {
    @MainActor
    func values(for search: AudioSearch) async throws -> [AmbientSoundEntity] {
        Self.scenes(for: search, in: player.resolvedScenes(), loaded: player.currentPreset?.id)
            .map(AmbientSoundEntity.init)
    }

    /// Internal for tests.
    @MainActor
    static func scenes(for search: AudioSearch, in scenes: [Preset], loaded: UUID?) -> [Preset] {
        switch search.criteria {
        case .searchQuery(let request):
            return SceneQuery.scenes(forRequest: request, in: scenes)
        case .unspecified:
            // "Play something": the scene that's already loaded, then the
            // user's own order.
            return scenes.filter { $0.id == loaded } + scenes.filter { $0.id != loaded }
        case .url:
            // A scene link only ever opens a confirmation in the app.
            return []
        @unknown default:
            return []
        }
    }
}

@available(iOS 27.0, macOS 27.0, *)
@UnionValue
enum HushAudioItem {
    case ambientSound(AmbientSoundEntity)
}

@available(iOS 27.0, macOS 27.0, *)
@AppEnum(schema: .audio.playbackAttributes)
nonisolated enum HushPlaybackAttributes: String {
    case shuffle
    case `repeat`

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .shuffle: "Shuffle",
        .repeat: "Repeat",
    ]
}

@available(iOS 27.0, macOS 27.0, *)
@AppEnum(schema: .audio.queueInsertionLocation)
nonisolated enum HushQueueLocation: String {
    case next
    case tail

    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .next: "Play Next",
        .tail: "Play Last",
    ]
}

/// The schema asks for the type. Hush never makes one: scenes start at once.
@available(iOS 27.0, macOS 27.0, *)
@AppEntity(schema: .audio.warmupAudioQueueResult)
struct HushWarmupResult: TransientAppEntity {
    init() {}

    var displayRepresentation: DisplayRepresentation { "Scene" }
}

@available(iOS 27.0, macOS 27.0, *)
@AppIntent(schema: .audio.playAudio)
struct PlayAmbientSoundIntent: AudioPlaybackIntent {
    /// For Siri only: the Shortcuts app already has Play Scene.
    static let isAssistantOnly = true

    var audioEntity: HushAudioItem
    // Scenes loop and there's no queue, so these three change nothing.
    var playbackAttributes: Set<HushPlaybackAttributes>
    var warmupAudioQueueResult: HushWarmupResult?
    var queueLocation: HushQueueLocation?

    @Dependency private var player: PlayerViewModel

    @MainActor
    func perform() async throws -> some IntentResult {
        guard case .ambientSound(let sound) = audioEntity else {
            throw PlaybackIntentError.nothingToPlay
        }
        guard player.playScene(id: sound.id) != nil else {
            throw SceneIntentError.sceneNotFound(name: sound.title)
        }
        return .result()
    }
}
