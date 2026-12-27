#if os(macOS)
import Foundation
import Observation
import SwiftData

/// One scene in the sidebar, and what can be done to it.
struct MacSceneEntry: Identifiable {
    let preset: Preset
    /// The stored record: a scene the user made, or the edited version of a
    /// built-in.
    let saved: SavedPreset?
    let isRenamed: Bool

    var id: UUID { preset.id }
    var isBuiltIn: Bool { Preset.builtIn.contains { $0.id == id } }
    var original: Preset? { Preset.builtIn.first { $0.id == id } }
    private var isEdited: Bool { isBuiltIn && saved != nil }

    var canReset: Bool { isBuiltIn && (isEdited || isRenamed) }
    /// An edited built-in stays listed even when its stock version is
    /// hidden, so it has to be reset first.
    var canHide: Bool { isBuiltIn && !isEdited }
    var canDelete: Bool { !isBuiltIn }
}

/// The scene list behind the sidebar, the Scenes menu and the menu bar
/// panel. Every change to a scene on the Mac goes through here, so all three
/// stay in step.
@Observable
final class MacSceneStore {
    private(set) var entries: [MacSceneEntry] = []
    private(set) var hidden: [Preset] = []

    @ObservationIgnored let context: ModelContext
    @ObservationIgnored private let defaults: UserDefaults

    init(context: ModelContext, defaults: UserDefaults = .standard) {
        self.context = context
        self.defaults = defaults
        refresh()
    }

    var hasCustomOrder: Bool { !SceneOrderStore.order(in: defaults).isEmpty }
    var hasRenamedBuiltIns: Bool { !BuiltInSceneStore.renamed(in: defaults).isEmpty }

    func entry(_ id: UUID?) -> MacSceneEntry? {
        entries.first { $0.id == id }
    }

    func refresh() {
        let descriptor = FetchDescriptor<SavedPreset>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let saved = (try? context.fetch(descriptor)) ?? []
        let hiddenIDs = BuiltInSceneStore.hidden(in: defaults)
        let renamed = BuiltInSceneStore.renamed(in: defaults)
        entries = ordered(saved: saved, order: SceneOrderStore.order(in: defaults)).map {
            MacSceneEntry(preset: $0.preset, saved: $0.saved, isRenamed: $0.saved == nil && renamed[$0.preset.id] != nil)
        }
        hidden = SceneOrdering.hiddenBuiltIns(savedIDs: Set(saved.map(\.stableID)), hidden: hiddenIDs, renamed: renamed)
    }

    private func ordered(saved: [SavedPreset], order: [UUID]) -> [(preset: Preset, saved: SavedPreset?)] {
        SceneOrdering.ordered(
            saved: saved,
            stableID: \.stableID,
            toPreset: { $0.toPreset() },
            hidden: BuiltInSceneStore.hidden(in: defaults),
            renamed: BuiltInSceneStore.renamed(in: defaults),
            order: order
        )
    }

    private func commit() {
        try? context.save()
        refresh()
    }

    // MARK: Changes

    /// Returns the name that stuck, or nil when there was nothing to change.
    @discardableResult
    func rename(_ id: UUID, to newName: String) -> String? {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let entry = entry(id), !name.isEmpty, name != entry.preset.name else { return nil }
        if let saved = entry.saved {
            saved.name = name
        } else {
            var renamed = BuiltInSceneStore.renamed(in: defaults)
            // Typing the original name back is the same as never renaming.
            renamed[id] = name == entry.original?.name ? nil : name
            defaults.set(BuiltInSceneStore.encode(renamed), forKey: PrefsKey.renamedBuiltInPresets)
        }
        commit()
        return name
    }

    func hide(_ id: UUID) {
        guard entry(id)?.canHide == true else { return }
        var ids = BuiltInSceneStore.hidden(in: defaults)
        ids.insert(id)
        defaults.set(BuiltInSceneStore.encode(ids), forKey: PrefsKey.hiddenBuiltInPresets)
        refresh()
    }

    func show(_ id: UUID) {
        BuiltInSceneStore.unhide(id, in: defaults)
        refresh()
    }

    func showAll() {
        defaults.removeObject(forKey: PrefsKey.hiddenBuiltInPresets)
        refresh()
    }

    func delete(_ id: UUID) {
        guard let entry = entry(id), entry.canDelete, let saved = entry.saved else { return }
        context.delete(saved)
        SceneOrderStore.prune(id, in: defaults)
        commit()
    }

    /// Back to how the built-in shipped: its sounds and its name.
    @discardableResult
    func reset(_ id: UUID) -> Preset? {
        guard let entry = entry(id), entry.canReset else { return nil }
        var renamed = BuiltInSceneStore.renamed(in: defaults)
        renamed[id] = nil
        defaults.set(BuiltInSceneStore.encode(renamed), forKey: PrefsKey.renamedBuiltInPresets)
        if let saved = entry.saved { context.delete(saved) }
        commit()
        return entry.original
    }

    /// The built-ins whose names changed back.
    func resetNames() -> [Preset] {
        let changed = entries.filter { $0.isRenamed }.compactMap(\.original)
        defaults.removeObject(forKey: PrefsKey.renamedBuiltInPresets)
        refresh()
        return changed
    }

    func resetOrder() {
        SceneOrderStore.reset(in: defaults)
        refresh()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        store(order: SceneOrdering.moving(entries.map(\.id), fromOffsets: source, toOffset: destination))
    }

    func move(_ id: UUID, by step: Int) {
        guard let order = SceneOrdering.moving(id, by: step, in: entries.map(\.id)) else { return }
        store(order: order)
    }

    private func store(order visible: [UUID]) {
        let order = SceneOrdering.storedOrder(
            afterReordering: visible,
            previous: SceneOrderStore.order(in: defaults),
            defaultOrder: ordered(saved: entries.compactMap(\.saved), order: []).map(\.preset.id)
        )
        defaults.set(SceneOrderStore.encode(order), forKey: PrefsKey.sceneOrder)
        refresh()
    }
}
#endif
