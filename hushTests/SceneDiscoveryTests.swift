import AppIntents
import CoreSpotlight
import Foundation
import MediaIntents
import SwiftData
import Testing
@testable import hush

// How the system finds scenes: Spotlight, Siri's audio requests, and the
// donations behind suggestions. Nothing here writes to the real index.

@MainActor
private func scene(_ name: String, _ types: [SoundType] = [.pinkNoise], id: UUID = UUID()) -> Preset {
    Preset(id: id, name: name, icon: "star.fill",
           sources: types.map { SoundSource(type: $0, volume: 0.5) }, isBuiltIn: false)
}

/// Stands in for Spotlight.
@MainActor
private final class FakeIndex {
    struct Refused: Error {}

    var names: [UUID: String] = [:]
    var added: [[String]] = []
    var removed: [Set<UUID>] = []
    var refuses = false

    func makeIndexer(_ defaults: UserDefaults) -> SceneIndexer {
        SceneIndexer(defaults: defaults) { [self] scenes in
            if refuses { throw Refused() }
            added.append(scenes.map(\.name))
            for scene in scenes { names[scene.id] = scene.name }
        } remove: { [self] ids in
            if refuses { throw Refused() }
            removed.append(Set(ids))
            for id in ids { names[id] = nil }
        }
    }
}

@MainActor
private func withDefaults(_ body: (UserDefaults) async throws -> Void) async rethrows {
    let name = "SceneDiscoveryTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    try await body(defaults)
}

@MainActor
struct SceneIndexerTests {
    @Test func firstUpdateWritesEverything() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            await index.makeIndexer(defaults).update(with: [scene("Rain"), scene("Forest")]).value
            #expect(Set(index.names.values) == ["Rain", "Forest"])
            #expect(index.removed.isEmpty)
        }
    }

    @Test func laterUpdatesWriteOnlyWhatChanged() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let indexer = index.makeIndexer(defaults)
            let rain = scene("Rain"), forest = scene("Forest")
            await indexer.update(with: [rain, forest]).value
            await indexer.update(with: [rain, forest]).value
            #expect(index.added.count == 1, "Nothing changed, so nothing is written")

            var renamed = forest
            renamed.name = "Deep Forest"
            await indexer.update(with: [rain, renamed]).value
            #expect(index.added.last == ["Deep Forest"])
        }
    }

    @Test func newSoundsInASceneUpdateIt() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let indexer = index.makeIndexer(defaults)
            let id = UUID()
            await indexer.update(with: [scene("Mine", [.pinkNoise], id: id)]).value
            await indexer.update(with: [scene("Mine", [.brownNoise], id: id)]).value
            #expect(index.added.count == 2)
        }
    }

    @Test func deletedSceneLeavesTheIndex() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let indexer = index.makeIndexer(defaults)
            let rain = scene("Rain"), forest = scene("Forest")
            await indexer.update(with: [rain, forest]).value
            await indexer.update(with: [rain]).value
            #expect(index.removed == [[forest.id]])
            #expect(Array(index.names.values) == ["Rain"])
        }
    }

    @Test func sceneDeletedBeforeALaunchIsStillRemoved() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let rain = scene("Rain"), forest = scene("Forest")
            await index.makeIndexer(defaults).update(with: [rain, forest]).value
            await index.makeIndexer(defaults).update(with: [rain]).value
            #expect(Array(index.names.values) == ["Rain"])
        }
    }

    @Test func resettingTheAppStillRemovesItsScenes() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let indexer = index.makeIndexer(defaults)
            let rain = scene("Rain"), mine = scene("Mine")
            await indexer.update(with: [rain, mine]).value
            defaults.removeObject(forKey: PrefsKey.indexedScenes)
            await indexer.update(with: [rain]).value
            #expect(Array(index.names.values) == ["Rain"])
        }
    }

    @Test func failedWriteIsTriedAgain() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let indexer = index.makeIndexer(defaults)
            let rain = scene("Rain")
            index.refuses = true
            await indexer.update(with: [rain]).value
            #expect(index.names.isEmpty)
            index.refuses = false
            await indexer.update(with: [rain]).value
            #expect(Array(index.names.values) == ["Rain"])
        }
    }

    @Test func updatesInARowEndOnTheNewest() async {
        await withDefaults { defaults in
            let index = FakeIndex()
            let indexer = index.makeIndexer(defaults)
            let id = UUID()
            indexer.update(with: [scene("One", id: id)])
            indexer.update(with: [scene("Two", id: id)])
            await indexer.update(with: [scene("Three", id: id)]).value
            #expect(index.names[id] == "Three")
        }
    }
}

@MainActor
struct SceneEntityIndexTests {
    @Test func spotlightGetsTheSoundsToo() {
        let entity = SceneEntity(scene("Night Desk", [.pinkNoise, .brownNoise]))
        let sounds = [SoundType.pinkNoise.rawValue, SoundType.brownNoise.rawValue]
        #expect(entity.sounds == sounds)
        #expect(entity.attributeSet.keywords == sounds)
        #expect(sounds.allSatisfy { entity.attributeSet.contentDescription?.contains($0) == true })
    }
}

@MainActor
struct SceneRequestTests {
    @Test func sceneNameWinsOverSounds() {
        let scenes = [scene("Desk", [.pinkNoise]), scene("Pink", [.brownNoise])]
        #expect(SceneQuery.scenes(forRequest: "pink", in: scenes).map(\.name) == ["Pink"])
    }

    @Test func findsASceneByTheSoundsInIt() {
        let scenes = [scene("Forest", [.brownNoise]), scene("Desk", [.pinkNoise])]
        #expect(SceneQuery.scenes(forRequest: "play some pink sounds", in: scenes).map(\.name) == ["Desk"])
    }

    @Test func moreSharedWordsComeFirst() {
        let scenes = [scene("A", [.brownNoise]), scene("B", [.pinkNoise])]
        #expect(SceneQuery.scenes(forRequest: "the pink noise please", in: scenes).map(\.name) == ["B", "A"])
    }

    @Test func wordsMatchFromTheirStart() {
        let scenes = [scene("Night Train"), scene("Rain on Glass")]
        #expect(SceneQuery.scenes(forRequest: "rainy evening", in: scenes).map(\.name) == ["Rain on Glass"])
        #expect(SceneQuery.scenes(forRequest: "some rain", in: scenes).map(\.name) == ["Rain on Glass"])
    }

    @Test(arguments: ["", "   ", "play some sounds", "bagpipes"])
    func nothingToGoOnFindsNothing(_ request: String) {
        #expect(SceneQuery.scenes(forRequest: request, in: [scene("Desk"), scene("Forest")]).isEmpty)
    }

    @Test func audioSearchCoversEveryKindOfRequest() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return }
        let first = scene("Desk"), loaded = scene("Forest")
        func names(_ criteria: AudioSearch.Criteria) -> [String] {
            AmbientSoundQuery.scenes(for: AudioSearch(criteria: criteria), in: [first, loaded], loaded: loaded.id)
                .map(\.name)
        }
        #expect(names(.searchQuery("desk")) == ["Desk"])
        #expect(names(.unspecified) == ["Forest", "Desk"], "The loaded scene comes first")
        #expect(names(.url([URL(string: "https://hush.abdeen.dev/scene#x")!])).isEmpty,
                "A link must never play without a tap")
    }
}

/// Starts the shared engine, so it runs in step with itself and stops after.
@MainActor
@Suite(.serialized)
struct SceneDonationTests {
    @Test func startingAListedSceneTellsTheSystem() {
        let vm = PlayerViewModel()
        var donated: [UUID] = []
        vm.donateScene = { donated.append($0.id) }
        guard let listed = vm.resolvedScenes().first else { return }
        vm.startScene(listed)
        vm.stop()
        #expect(vm.currentPreset?.id == listed.id)
        #expect(donated == [listed.id])
    }

    @Test func aSceneFromALinkIsNotDonated() {
        let vm = PlayerViewModel()
        var donated = 0
        vm.donateScene = { _ in donated += 1 }
        let linked = scene("From a Friend")
        vm.startScene(linked)
        vm.stop()
        #expect(vm.currentPreset?.id == linked.id)
        #expect(donated == 0)
    }

    @Test func shortcutsAreNotDonatedTwice() {
        let vm = PlayerViewModel()
        var donated = 0
        vm.donateScene = { _ in donated += 1 }
        guard let listed = vm.resolvedScenes().first else { return }
        #expect(vm.playScene(id: listed.id) != nil)
        vm.stop()
        #expect(donated == 0)
    }
}
