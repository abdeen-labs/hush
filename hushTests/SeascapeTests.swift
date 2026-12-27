import Foundation
import SwiftUI
import Testing
@testable import hush

@MainActor
struct SeascapeStateTests {
    private func asset(_ id: String, _ volume: Float = 0.8) throws -> SoundSource {
        SoundSource(asset: try #require(SoundAssetRegistry.asset(withID: id)), volume: volume)
    }

    @Test func aPlaceBeatsNoiseForTheMood() throws {
        let mix = [SoundSource(type: .brownNoise, volume: 1), try asset("moodist.rain.light", 0.2)]
        #expect(SeascapeState.mood(for: mix) == .rain)
        #expect(SeascapeState.mood(for: [SoundSource(type: .brownNoise, volume: 1)]) == .still)
        #expect(SeascapeState.mood(for: []) == .still)
        // A tone over a place colors its sky, not the place.
        let toneOverSurf = [SoundSource(type: .surf, volume: 0.4), SoundSource(type: .windChimes, volume: 0.9)]
        #expect(SeascapeState.mood(for: toneOverSurf) == .ocean)
        #expect(SeascapeState(sources: toneOverSurf, isDark: true).aurora > 0.85)
        #expect(SeascapeState.mood(for: [SoundSource(type: .pinkNoise, volume: 0.9), SoundSource(type: .drone, volume: 0.2)]) == .aurora)
        #expect(SeascapeState.mood(for: [SoundSource(type: .rain, volume: 0.05)]) == .rain)
    }

    @Test func rainWithThunderIsAStorm() throws {
        #expect(SeascapeState.mood(for: [try asset("moodist.rain.heavy", 1), try asset("sample.storm.thunder", 0.4)]) == .storm)
    }

    @Test func loudestPlaceWins() throws {
        #expect(SeascapeState.mood(for: [try asset("sample.fire.crackling", 0.9), try asset("moodist.rain.window", 0.3)]) == .ember)
        #expect(SeascapeState.mood(for: [try asset("sample.fire.crackling", 0.3), try asset("moodist.rain.window", 0.9)]) == .rain)
    }

    @Test func legacyTypesReadLikeTheirAssets() {
        #expect(SeascapeState.mood(for: [SoundSource(type: .ocean, volume: 0.5)]) == .ocean)
        #expect(SeascapeState.mood(for: [SoundSource(type: .birdsong, volume: 0.5)]) == .dawn)
    }

    @Test func moonRisesOnPlayRestsWhenPausedAndSetsWithTheTimer() {
        #expect(SeascapeState.altitude(isPlaying: false, timerRemaining: nil) == 0)
        #expect(SeascapeState.altitude(isPlaying: true, timerRemaining: nil) == 1)
        #expect(SeascapeState.altitude(isPlaying: true, timerRemaining: 1) == 1)
        #expect(SeascapeState.altitude(isPlaying: true, timerRemaining: 0.5) == 0)
        #expect(SeascapeState.altitude(isPlaying: true, timerRemaining: 0) == -1)
        #expect(SeascapeState.altitude(isPlaying: false, timerRemaining: nil, hasSet: true) == -1, "and stays set")
        #expect(SeascapeState.altitude(isPlaying: true, timerRemaining: nil, hasSet: true) == 1)
    }

    @Test func theMoonSinksSteadilyAndLeavesWithTheTime() {
        let path = (0...1000).reversed().map { SeascapeState.moonset(timerRemaining: Double($0) / 1000) }
        #expect(zip(path, path.dropFirst()).allSatisfy { $0 > $1 })
        // Its top edge goes under at about -0.33.
        #expect(SeascapeState.moonset(timerRemaining: 0.05) > -0.3, "still a sliver of it near the end")
    }

    /// Where the moon sits follows the layout; only the rest is eased.
    @Test func compositionIsItsOwnPart() {
        var state = SeascapeState(sources: [], isDark: true)
        state.altitude = 0.5
        let moved = state.composed(SeascapeComposition(moonX: 0.8, horizon: 0.3, moonRadius: 0.1))
        #expect(moved.composition == SeascapeComposition(moonX: 0.8, horizon: 0.3, moonRadius: 0.1))
        #expect(moved.altitude == 0.5)
        #expect(moved.composed(state.composition) == state)
    }

    @Test func vectorRoundTripsAndFillsTheShaderUniforms() throws {
        var state = SeascapeState(sources: [try asset("moodist.rain.light"), try asset("sample.birds.morning")], isDark: true)
        state.altitude = -0.4
        state.moonX = 0.3
        #expect(state.vector.values.count == SeascapeState.count)
        var copy = SeascapeState(sources: [], isDark: false)
        copy.vector = state.vector
        #expect(copy == state)
    }

    @Test func vectorArithmeticTreatsZeroAsZeros() {
        let v = SeascapeVector(values: [1, 2, 3])
        #expect(v + .zero == v)
        #expect(v - v == SeascapeVector(values: [0, 0, 0]))
        #expect(SeascapeVector.zero - v == SeascapeVector(values: [-1, -2, -3]))
    }

    /// The front wave sits under the controls: body text has to read on it.
    @Test(arguments: SeascapeMood.allCases, [true, false])
    func textReadsOnTheFrontWave(mood: SeascapeMood, isDark: Bool) {
        let wave = SeascapePalette.palette(for: mood, isDark: isDark).waves[3].luminance
        let text = (isDark ? SeascapeRGB(0.952, 0.948, 0.928) : SeascapeRGB(0.110, 0.100, 0.088)).luminance
        let ratio = (max(wave, text) + 0.05) / (min(wave, text) + 0.05)
        #expect(ratio >= 7, "\(mood) \(isDark ? "dark" : "light"): \(ratio)")
    }
}

@MainActor
struct LevelDriftTests {
    @Test func neverLouderThanSetAndNeverFarBelow() {
        for _ in 0..<20 {
            let seed = UUID()
            for second in stride(from: 0.0, through: 1200, by: 1.7) {
                let gain = LevelDrift.gain(at: second, seed: seed)
                #expect(gain <= 1.0001 && gain >= Float(1 - LevelDrift.depth) - 0.0001)
            }
        }
    }

    @Test func movesTooSlowlyToHearAStep() {
        let seed = UUID()
        for tick in 0..<3000 {
            let a = LevelDrift.gain(at: Double(tick) / 10, seed: seed)
            let b = LevelDrift.gain(at: Double(tick + 1) / 10, seed: seed)
            #expect(abs(a - b) < 0.01)
        }
    }

    @Test func layersDriftApart() {
        let a = UUID(), b = UUID()
        let gap = stride(from: 0.0, to: 300, by: 5).map {
            abs(LevelDrift.gain(at: $0, seed: a) - LevelDrift.gain(at: $0, seed: b))
        }.max() ?? 0
        #expect(gap > 0.02)
    }
}

@MainActor
struct LevelFaderTests {
    @Test func dragMapsWidthToLevelAndClamps() {
        #expect(LevelFader.level(from: 0.5, translation: 50, width: 200) == 0.75)
        #expect(LevelFader.level(from: 0.9, translation: 100, width: 200) == 1)
        #expect(LevelFader.level(from: 0.1, translation: -100, width: 200) == 0)
        #expect(LevelFader.level(from: 0.4, translation: 10, width: 0) == 0.4)
    }

    @Test func detentsTickPerTenthAndMarkTheEnds() {
        #expect(LevelFader.Detent(0.42) == LevelFader.Detent(0.48))
        #expect(LevelFader.Detent(0.42) != LevelFader.Detent(0.52))
        #expect(LevelFader.Detent(0).isEnd)
        #expect(LevelFader.Detent(1).isEnd)
        #expect(!LevelFader.Detent(0.02).isEnd)
    }
}
