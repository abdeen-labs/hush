import AppIntents
import CoreSpotlight
import os.log

private let indexLogger = Logger(subsystem: "dev.abdeen.hush", category: "SceneIndexer")

/// Keeps the scene list searchable in Spotlight, and drops what the system
/// learned about scenes that are gone.
///
/// The first update of a launch writes every scene, in case the system lost
/// its index. Later ones write only what changed.
final class SceneIndexer {
    static let shared = SceneIndexer()

    /// Named, as Apple asks of shipping apps. `SceneQuery` reindexes into it.
    nonisolated static var index: CSSearchableIndex { CSSearchableIndex(name: "HushScenes") }

    typealias Add = ([SceneEntity]) async throws -> Void
    typealias Remove = ([UUID]) async throws -> Void

    private let add: Add
    private let remove: Remove
    private let defaults: UserDefaults
    /// What Spotlight shows for each scene. Empty until this launch's first
    /// successful write.
    private var written: [UUID: SceneEntity.Summary] = [:]
    /// The newest list still to write. Older ones waiting are skipped.
    private var pending: [SceneEntity]?
    private var worker: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        add: @escaping Add = SceneIndexer.addToSpotlight,
        remove: @escaping Remove = SceneIndexer.removeFromSystem
    ) {
        self.defaults = defaults
        self.add = add
        self.remove = remove
    }

    /// Returns the running write, for tests to wait on.
    @discardableResult
    func update(with scenes: [Preset]) -> Task<Void, Never> {
        pending = scenes.map(SceneEntity.init)
        if let worker { return worker }
        let task = Task {
            while let scenes = pending {
                pending = nil
                await write(scenes)
            }
            worker = nil
        }
        worker = task
        return task
    }

    private func write(_ scenes: [SceneEntity]) async {
        let current = Dictionary(scenes.map { ($0.id, $0.summary) }, uniquingKeysWith: { first, _ in first })
        // Settings → Reset erases the stored list, so what this launch wrote
        // counts too.
        let known = storedIDs.union(written.keys)
        let gone = known.subtracting(current.keys)
        let changed = scenes.filter { written[$0.id] != $0.summary }
        guard !gone.isEmpty || !changed.isEmpty else { return }

        // Stored before writing: if Hush is killed halfway, the next launch
        // still knows about everything that might be in there.
        storedIDs = known.union(current.keys)
        do {
            if !gone.isEmpty { try await remove(Array(gone)) }
            if !changed.isEmpty { try await add(changed) }
            written = current
            storedIDs = Set(current.keys)
        } catch {
            // `written` is unchanged, so the next update tries again.
            indexLogger.error("Scene index update failed: \(error.localizedDescription)")
        }
    }

    private var storedIDs: Set<UUID> {
        get { Set((defaults.stringArray(forKey: PrefsKey.indexedScenes) ?? []).compactMap(UUID.init)) }
        set { defaults.set(newValue.map(\.uuidString).sorted(), forKey: PrefsKey.indexedScenes) }
    }

    // MARK: - The system

    private static func addToSpotlight(_ scenes: [SceneEntity]) async throws {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        try await index.indexAppEntities(scenes)
    }

    private static func removeFromSystem(_ ids: [UUID]) async throws {
        // Best effort: suggestions for a missing scene only fail politely.
        for id in ids {
            _ = try? await IntentDonationManager.shared.deleteDonations(
                matching: .entityIdentifier(EntityIdentifier(for: SceneEntity.self, identifier: id))
            )
        }
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        try await index.deleteAppEntities(identifiedBy: ids, ofType: SceneEntity.self)
    }
}

// MARK: - The player's side

extension PlayerViewModel {
    /// Tells Siri, Shortcuts and Spotlight which scenes exist. Runs at launch
    /// and whenever Hush leaves the foreground, so scenes added, renamed or
    /// hidden meanwhile can be spoken and searched for.
    func shareScenesWithSystem() {
        HushShortcuts.updateAppShortcutParameters()
        // Reading the scenes can wait until launch is out of the way.
        Task { SceneIndexer.shared.update(with: resolvedScenes()) }
    }

    /// Plays a scene someone picked in the app, and tells the system, which
    /// learns when to suggest it. Shortcuts and Siri use `playScene(id:)`:
    /// the system already knows about those.
    func startScene(_ scene: Preset) {
        loadPreset(scene)
        // A scene played from a link isn't in the list, so a suggestion
        // couldn't play it.
        guard let listed = self.scene(withID: scene.id) else { return }
        donateScene(SceneEntity(listed))
    }
}
