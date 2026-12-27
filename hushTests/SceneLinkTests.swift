import Foundation
import SwiftData
import Testing
@testable import hush

private func read(_ query: String) throws -> SceneLink {
    try SceneLink(#require(URL(string: "hush://scene?\(query)")))
}

@MainActor
struct SceneLinkRoundTripTests {
    @Test func everyBuiltInSceneSurvives() throws {
        for scene in Preset.builtIn {
            let sent = try #require(SceneLink.outgoing(scene))
            #expect(sent.omittedSounds == 0)
            let link = try SceneLink(sent.url)
            #expect(link.scene.name == scene.name)
            #expect(link.scene.icon == scene.icon)
            #expect(SoundSource.mixesMatch(link.scene.sources, scene.sources), "\(scene.name): \(sent.url)")
            #expect(link.skippedSounds == 0)
        }
    }

    @Test func everySoundTravels() throws {
        let generated = SoundType.allCases.filter { $0 != .sampleAsset }.map { SoundSource(type: $0, volume: 0.37) }
        let recorded = SoundAssetRegistry.bundled.map { SoundSource(asset: $0, volume: 0.62) }
        for source in generated + recorded {
            let sent = try #require(SceneLink.outgoing(name: "One", icon: "moon.fill", sources: [source]))
            let back = try #require(try SceneLink(sent.url).scene.sources.first)
            #expect(back.type == source.type)
            #expect(back.assetID == source.assetID)
            #expect(abs(back.volume - source.volume) < 0.001)
        }
    }

    @Test func parametersTravel() throws {
        let mix = [
            SoundSource(type: .binauralBeats, volume: 0.3, binauralRange: .smr, binauralFrequency: 13.25),
            SoundSource(type: .pureTone, volume: 0.2, toneFrequency: 528),
            SoundSource(type: .speechMasking, volume: 0.8, maskingStrength: 0.65),
        ]
        let sent = try #require(SceneLink.outgoing(name: "Tones", icon: "sparkles", sources: mix))
        #expect(SoundSource.mixesMatch(try SceneLink(sent.url).scene.sources, mix))
    }

    @Test(arguments: ["Rain + Wind", "50% & more = ?", "Café Nuit #2", "雨の夜", "👩‍👩‍👧 night", "a:b;c/d"])
    func namesTravel(_ name: String) throws {
        let sent = try #require(SceneLink.outgoing(
            name: name, icon: "moon.fill", sources: [SoundSource(type: .rain)]
        ))
        #expect(!sent.url.absoluteString.contains("+"))
        #expect(try SceneLink(sent.url).scene.name == name)
    }

    @Test func theLongestSceneFitsTheCap() throws {
        let longest = try #require(SoundAssetRegistry.bundled.max { $0.id.count < $1.id.count })
        let sent = try #require(SceneLink.outgoing(
            name: String(repeating: "👨‍👩‍👧‍👦", count: 200),
            icon: "bolt.trianglebadge.exclamationmark.fill",
            sources: Array(repeating: SoundSource(asset: longest), count: 6)
        ))
        #expect(sent.url.absoluteString.utf8.count < SceneLink.maxLength)
        #expect(try SceneLink(sent.url).scene.sources.count == 6)
    }

    @Test func importedSoundsStayBehind() throws {
        let imported = SoundSource(type: .sampleAsset, assetID: UserSoundAsset.assetID(for: UUID()))
        let sent = try #require(SceneLink.outgoing(
            name: "Mixed", icon: "moon.fill", sources: [SoundSource(type: .rain), imported]
        ))
        #expect(sent.omittedSounds == 1)
        #expect(!sent.url.absoluteString.contains("user."))
        #expect(try SceneLink(sent.url).scene.sources.count == 1)
        #expect(SceneLink.outgoing(name: "Mine", icon: "moon.fill", sources: [imported]) == nil)
        #expect(SceneShareLink.note(omitted: 0) == nil)
        #expect(SceneShareLink.note(omitted: 1) == "Without 1 imported sound")
    }

    @Test func linksOpenOnTheWebAndInTheApp() throws {
        let scene = [SoundSource(type: .rainfall, volume: 0.6, character: 0.8, motion: .orbit), SoundSource(type: .brownNoise, volume: 0.4)]
        let sent = try #require(SceneLink.outgoing(name: "Näht & Day", icon: "moon.fill", sources: scene)).url
        #expect(sent.absoluteString.hasPrefix("https://hush.abdeen.dev/scene#v=1&"))
        // Nothing about the scene goes to the server.
        #expect(sent.query() == nil)

        let fields = try #require(sent.fragment(percentEncoded: true))
        let inApp = try #require(URL(string: "hush://scene?" + fields))
        for url in [sent, inApp] {
            let back = try SceneLink(url).scene
            #expect(back.name == "Näht & Day")
            #expect(SoundSource.mixesMatch(back.sources, scene))
        }
    }

    @Test func writingBadNumbersStaysReadable() throws {
        let odd = SoundSource(type: .pureTone, volume: .nan, toneFrequency: .infinity)
        let sent = try #require(SceneLink.outgoing(name: "", icon: "nope", sources: [odd]))
        let back = try SceneLink(sent.url).scene
        #expect(back.sources.first?.volume == 0)
        #expect(back.name == SceneLink.fallbackName)
        #expect(back.icon == SceneLink.fallbackIcon)
    }
}

@MainActor
struct SceneLinkHostileInputTests {
    @Test(arguments: [
        "https://scene?s=rain:50", "https://hush.abdeen.dev/#s=rain:50", "https://hush.abdeen.dev/scenes#s=rain:50",
        "http://hush.abdeen.dev/scene#s=rain:50", "https://hush.abdeen.dev.example.com/scene#s=rain:50",
        "hush://settings?s=rain:50", "hush:scene?s=rain:50", "hush://", "file:///scene",
    ])
    func otherURLsAreNotSceneLinks(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(throws: SceneLink.ReadError.notASceneLink) { try SceneLink(url) }
    }

    @Test(arguments: ["", "n=Empty&i=moon.fill", "s=", "s=:::", "s=nonsense:50", "s=user.6F1C:50", "s=sample-asset:50", "s=%FF:50"])
    func nothingPlayableIsRejected(_ query: String) {
        #expect(throws: SceneLink.ReadError.unreadable) { try read(query) }
    }

    @Test func userSoundsAreNeverResolved() throws {
        let link = try read("s=rain:50&s=user.\(UUID().uuidString):90&s=../../etc/passwd:10")
        #expect(link.scene.sources.map(\.type) == [.rain])
        #expect(link.skippedSounds == 2)
    }

    @Test func oversizedLinksAreRejected() {
        #expect(throws: SceneLink.ReadError.unreadable) {
            try read("s=rain:50&n=" + String(repeating: "a", count: 5000))
        }
    }

    @Test func layersAreCapped() throws {
        let link = try read(Array(repeating: "s=rain:50", count: 40).joined(separator: "&"))
        #expect(link.scene.sources.count == 6)
        #expect(link.skippedSounds == 34)
        #expect(Set(link.scene.sources.map(\.id)).count == 6)
    }

    @Test(arguments: [
        ("rain:900", Float(1)), ("rain:-5", 0), ("rain:0", 0), ("rain:nan", 0.5), ("rain:inf", 0.5),
        ("rain:1e9", 0.5), ("rain:0x40", 0.5), ("rain:", 0.5), ("rain", 0.5), ("rain:99999999999999999999", 0.5),
    ])
    func levelsAreClamped(_ layer: String, _ expected: Float) throws {
        #expect(try read("s=\(layer)").scene.sources.first?.volume == expected)
    }

    @Test func parametersAreClamped() throws {
        let sources = try read(
            "s=binaural-beats:50:rgamma:h9000&s=binaural-beats:50:rzeta:h9000&s=pure-tone:50:t19000"
                + "&s=drone:50:t-3&s=speech-masking:50:m700&s=isochronic-tones:50:hnan"
        ).scene.sources
        #expect(sources[0].binauralRange == .gamma)
        #expect(sources[0].binauralFrequency == 42)
        #expect(sources[1].binauralRange == nil)
        #expect(sources[1].binauralFrequency == 42)
        #expect(sources[2].toneFrequency == 963)
        #expect(sources[3].toneFrequency == 174)
        #expect(sources[4].maskingStrength == 1)
        #expect(sources[5].binauralFrequency == nil)
    }

    @Test func settingsOnlyReachTheSoundsThatHaveThem() throws {
        let rain = try #require(try read("s=rain:50:t852:m100:rgamma:h40").scene.sources.first)
        #expect(rain.toneFrequency == nil && rain.maskingStrength == nil)
        #expect(rain.binauralRange == nil && rain.binauralFrequency == nil)

        let moving = try read("s=rain:50:porbit&s=rain:50:pspin&s=binaural-beats:50:porbit").scene.sources
        #expect(moving.map(\.motion) == [.orbit, nil, nil])
    }

    @Test func futureFieldsAreIgnored() throws {
        let link = try read("v=9&z=new&n=Later&s=rain:50:q12:zz&s=laser-harp:80&drift=1")
        #expect(link.scene.name == "Later")
        #expect(link.scene.sources.count == 1)
        #expect(link.skippedSounds == 1)
    }

    @Test func namesAreCleaned() throws {
        #expect(SceneLink.cleanName("  Rainy\n\tNight\u{0} ") == "Rainy Night")
        // Right-to-left override and zero-width space.
        #expect(SceneLink.cleanName("a\u{202E}b\u{200B}c") == "abc")
        #expect(SceneLink.cleanName(String(repeating: "x", count: 500)).count == SceneLink.maxNameLength)
        #expect(SceneLink.cleanName("e" + String(repeating: "\u{301}", count: 1000)).unicodeScalars.count <= 80)
        #expect(try read("s=rain:50&n=%20%20").scene.name == SceneLink.fallbackName)
        #expect(try read("s=rain:50&n=First&n=Second").scene.name == "First")
    }

    @Test func unknownIconsFallBack() throws {
        #expect(try read("s=rain:50&i=apple.logo").scene.icon == SceneLink.fallbackIcon)
        #expect(try read("s=rain:50&i=leaf.fill").scene.icon == "leaf.fill")
    }
}

@MainActor
struct SceneLinkAddingTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([SavedPreset.self, UserSoundAsset.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @Test func eachLinkGetsItsOwnIdentity() throws {
        let sent = try #require(SceneLink.outgoing(Preset.builtIn[0]))
        let first = try SceneLink(sent.url).scene, second = try SceneLink(sent.url).scene
        #expect(first.id != second.id)
        #expect(first.id != Preset.builtIn[0].id)
    }

    @Test func addingOnlyAdds() throws {
        let context = try makeContext()
        let mine = SavedPreset(name: "Night", icon: "moon.fill", sources: [SoundSource(type: .ocean)])
        context.insert(mine)
        let scene = try read("n=Night&s=rain:50").scene
        SceneLink.add(scene, to: context)

        let all = try context.fetch(FetchDescriptor<SavedPreset>())
        #expect(all.count == 2)
        #expect(mine.sources.map(\.type) == [.ocean])
        #expect(all.contains { $0.stableID == scene.id && $0.sources.map(\.type) == [.rain] })
    }

    @Test func recognizesASceneTheUserHas() throws {
        let focus = Preset.builtIn[0]
        let link = try SceneLink(#require(SceneLink.outgoing(focus)).url)
        #expect(SceneLink.existing(link.scene, in: Preset.builtIn)?.id == focus.id)
        var changed = link.scene
        changed.sources[0].volume = 0.05
        #expect(SceneLink.existing(changed, in: Preset.builtIn) == nil)
    }

    @Test func shareSheetThumbnailRenders() throws {
        let data = try #require(ScenePreviewImage(mood: .rain).png())
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func hushOwnsItsURLScheme() throws {
        let types = try #require(Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]])
        #expect(types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains(SceneLink.scheme) == true })
    }
}

#if os(iOS)
import SwiftUI

/// Writes PNGs of the sheet to look at, when asked (see `TimerActivityLookTests`).
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HUSH_RENDER_DIR"] != nil), .serialized)
struct SceneLinkSheetLook {
    @Test(arguments: [
        ("rain-dark", "n=Harbor%20Night&s=rain:60&s=moodist.nature.waves:35&s=brown-noise:25&s=laser-harp:50", false),
        ("ember-light", "n=Cabin&s=fire:80&s=moodist.rain.window:30", true),
        ("aurora-dark", "n=A%20rather%20long%20name%20for%20a%20scene&s=drone:60:t432&s=binaural-beats:30:ralpha:h10&s=pink-noise:20&s=wind:30&s=stream:25&s=moodist.things.clock:15", false),
        ("dawn-light", "n=Forest&s=birdsong:90&s=wind:40&s=stream:50", true),
    ])
    func render(_ name: String, _ query: String, _ isLight: Bool) async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["HUSH_RENDER_DIR"]))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let container = try ModelContainer(
            for: SavedPreset.self, UserSoundAsset.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = isLight ? .light : .dark
        window.rootViewController = UIHostingController(
            rootView: SceneLinkSheet(link: try read(query), player: PlayerViewModel()).modelContainer(container)
        )
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1.5))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(image.pngData()).write(to: folder.appending(path: "scene-link-\(name).png"))
    }
}
#endif
