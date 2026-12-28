import AppIntents
import CoreSpotlight

// Siri and Shortcuts: "Play <scene> in Hush" starts any scene in the user's
// list, built-in or saved. The intent runs in the app process. When Hush
// isn't running, the system launches it in the background, HushApp.init
// registers the PlayerViewModel, and audio starts with no window.
//
// The intent and query keep the target's default MainActor isolation:
// `nonisolated` on a type with `@Parameter`/`@Dependency` wrappers is a
// Swift 6 error. Plain value types (entity, error, provider) are
// `nonisolated`.

// MARK: - Scene entity

nonisolated struct SceneEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Scene"
    static var defaultQuery: SceneQuery { SceneQuery() }

    let id: UUID
    let name: String
    let icon: String
    /// The names of the sounds in it, so Spotlight finds a scene by those too.
    let sounds: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: icon))
    }

    @MainActor
    init(_ preset: Preset) {
        id = preset.id
        name = preset.name
        icon = preset.icon
        sounds = preset.sources.map(\.displayName)
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.contentDescription = sounds.formatted(.list(type: .and))
        attributes.keywords = sounds
        return attributes
    }

    /// Everything Spotlight shows, to tell whether it's out of date.
    struct Summary: Equatable {
        let name: String
        let icon: String
        let sounds: [String]
    }

    var summary: Summary { Summary(name: name, icon: icon, sounds: sounds) }
}

struct SceneQuery: EntityStringQuery {
    @Dependency private var player: PlayerViewModel

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [SceneEntity] {
        let scenes = player.resolvedScenes()
        return identifiers.compactMap { id in
            scenes.first { $0.id == id }.map(SceneEntity.init)
        }
    }

    /// The scene list in the user's order, for the Shortcuts picker and
    /// Siri's "Which scene?" follow-up.
    @MainActor
    func suggestedEntities() async throws -> [SceneEntity] {
        player.resolvedScenes().map(SceneEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [SceneEntity] {
        Self.scenes(matching: string, in: player.resolvedScenes()).map(SceneEntity.init)
    }

    /// Scenes whose name contains `query`, ignoring case and diacritics, so
    /// "cafe" finds "Café". An exact name match sorts first, so "Focus"
    /// picks Focus over Deep Focus. Internal for tests.
    @MainActor
    static func scenes(matching query: String, in scenes: [Preset]) -> [Preset] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let matches = scenes.filter { $0.name.localizedStandardContains(query) }
        let exact = matches.filter {
            $0.name.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        let exactIDs = Set(exact.map(\.id))
        return exact + matches.filter { !exactIDs.contains($0.id) }
    }

    /// Scenes for something said to Siri, which may name a scene ("Rainy
    /// Night") or only a sound in one ("some rain"). A name match wins.
    /// Otherwise the scenes that share the most words come first, with words
    /// in the name counting double. Internal for tests.
    @MainActor
    static func scenes(forRequest request: String, in scenes: [Preset]) -> [Preset] {
        let named = Self.scenes(matching: request, in: scenes)
        guard named.isEmpty else { return named }
        let asked = words(in: request).filter { $0.count > 2 && !fillerWords.contains($0) }
        guard !asked.isEmpty else { return [] }

        let scored = scenes.map { scene in
            let name = words(in: scene.name)
            let sounds = scene.sources.flatMap { words(in: $0.displayName) }
            let score = asked.reduce(0) { total, word in
                total + (matches(word, in: name) ? 2 : 0) + (matches(word, in: sounds) ? 1 : 0)
            }
            return (scene: scene, score: score)
        }
        // The offset keeps equal scores in the user's order.
        return scored.enumerated()
            .filter { $0.element.score > 0 }
            .sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }
            .map(\.element.scene)
    }

    private static let fillerWords: Set<String> = [
        "and", "for", "hush", "play", "scene", "scenes", "some", "sound", "sounds", "the", "with",
    ]

    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// Whole words or their beginnings, so "rain" finds Rainfall and "rainy"
    /// finds Rain, but "rain" doesn't find Train.
    private static func matches(_ word: String, in words: [String]) -> Bool {
        words.contains { $0.hasPrefix(word) || ($0.count > 3 && word.hasPrefix($0)) }
    }
}

/// Lets the system ask for the scenes again when it loses its index.
@available(iOS 27.0, macOS 27.0, *)
extension SceneQuery: IndexedEntityQuery {
    @MainActor
    func reindexEntities(for identifiers: [UUID], indexDescription: CSSearchableIndexDescription) async throws {
        try await SceneIndexer.index.indexAppEntities(entities(for: identifiers))
    }

    @MainActor
    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        try await SceneIndexer.index.indexAppEntities(suggestedEntities())
    }
}

// MARK: - Play Scene

struct PlaySceneIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Scene"
    static let description = IntentDescription("Starts playing one of your Hush scenes.")

    @Parameter(title: "Scene")
    var scene: SceneEntity

    @Dependency private var player: PlayerViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$scene)")
    }

    init() {}

    init(scene: SceneEntity) {
        self.scene = scene
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard player.playScene(id: scene.id) != nil else {
            throw SceneIntentError.sceneNotFound(name: scene.name)
        }
        // No spoken dialog: Siri talking over the sound it just started
        // would be the first thing the user hears.
        return .result()
    }
}

// MARK: - Open Scene

/// What tapping a scene in Spotlight does: opens Hush with it playing.
struct OpenSceneIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Scene"
    static let description = IntentDescription("Opens Hush and plays one of your scenes.")

    @Parameter(title: "Scene")
    var target: SceneEntity

    @Dependency private var player: PlayerViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$target)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        guard player.playScene(id: target.id) != nil else {
            throw SceneIntentError.sceneNotFound(name: target.name)
        }
        #if os(macOS)
        // Launching Hush doesn't bring back a window that was closed.
        MacModel.shared?.showMainWindow()
        #endif
        return .result()
    }
}

nonisolated enum SceneIntentError: Error, CustomLocalizedStringResourceConvertible {
    case sceneNotFound(name: String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .sceneNotFound(let name):
            "\(name) isn't in your Hush scenes anymore."
        }
    }
}

// MARK: - App Shortcuts

/// Siri phrases that work with no setup. Every phrase must name the app.
/// Scene names in phrases come from `SceneQuery.suggestedEntities()` and
/// refresh when `shareScenesWithSystem()` runs (launch and backgrounding).
nonisolated struct HushShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlaySceneIntent(),
            phrases: [
                "Play \(\.$scene) in \(.applicationName)",
                "Start \(\.$scene) in \(.applicationName)",
                "Play \(\.$scene) on \(.applicationName)",
                "Play a scene in \(.applicationName)",
                "Start a scene in \(.applicationName)",
            ],
            shortTitle: "Play Scene",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: PlayPauseIntent(),
            phrases: [
                "Play or pause \(.applicationName)",
                "Pause \(.applicationName)",
                "Resume \(.applicationName)",
            ],
            shortTitle: "Play or Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: StartTimerIntent(),
            phrases: [
                "Start a timer in \(.applicationName)",
                "Start a \(.applicationName) timer",
                "Set a \(.applicationName) timer",
            ],
            shortTitle: "Start Timer",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: StopPlaybackIntent(),
            phrases: [
                "Stop \(.applicationName)",
                "Turn off \(.applicationName)",
            ],
            shortTitle: "Stop",
            systemImageName: "stop.fill"
        )
    }
}
