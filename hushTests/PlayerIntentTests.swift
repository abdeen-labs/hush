import Foundation
import Testing
@testable import hush

@MainActor
@Suite(.serialized)
struct PlayerIntentTests {
    /// `loadLastMixIfNeeded` reads the saved session; keep each test's own.
    private func withSession(_ body: () async throws -> Void) async rethrows {
        let key = "lastSessionSources"
        let saved = UserDefaults.standard.data(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        try await body()
    }

    @Test func keepsTheMixOnScreen() async {
        await withSession {
            let player = PlayerViewModel()
            player.replaceActiveSources(with: [SoundSource(type: .drone)], preset: nil, animated: false)
            #expect(player.loadLastMixIfNeeded())
            #expect(player.activeSources.map(\.type) == [.drone])
        }
    }

    @Test func bringsBackTheLastSession() async {
        await withSession {
            let earlier = PlayerViewModel()
            earlier.replaceActiveSources(with: [SoundSource(type: .ocean)], preset: nil, animated: false)
            earlier.saveLastSession()

            let player = PlayerViewModel()
            #expect(player.loadLastMixIfNeeded())
            #expect(player.activeSources.map(\.type) == [.ocean])
            #expect(!player.isPlaying)
        }
    }

    @Test func fallsBackToTheFirstScene() async {
        await withSession {
            let player = PlayerViewModel()
            #expect(player.loadLastMixIfNeeded())
            #expect(player.currentPreset?.id == player.resolvedScenes().first?.id)
        }
    }

    @Test func cancelingTheTimerLeavesTheMix() async {
        let player = PlayerViewModel()
        player.timerState.start(duration: 600)
        player.replaceActiveSources(with: [SoundSource(type: .rain)], preset: nil, animated: false)
        await player.cancelTimerRemotely()
        #expect(!player.timerState.isRunning)
        #expect(player.activeSources.count == 1)
    }

    @Test func stopEndsSoundAndTimer() async {
        let player = PlayerViewModel()
        player.isPlaying = true
        player.timerState.start(duration: 600)
        await player.stopRemotely()
        #expect(!player.isPlaying)
        #expect(!player.timerState.isRunning)
    }
}
