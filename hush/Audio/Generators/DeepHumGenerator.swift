import Foundation

// A low hum at 136.1 Hz. Every partial has a twin 0.3 Hz higher, so the tone
// turns over slowly instead of standing still. The overtones do more than add
// color: a phone's speaker can't play the fundamental, and the ear works out
// the pitch from them. Warmth brings up the overtones and the octave below.
nonisolated final class DeepHumGenerator: TextureGenerator, @unchecked Sendable {
    private static var partialCount: Int { @inline(__always) get { 6 } }

    private struct State {
        var events: AudioRNG
        var drift: SlowRandom
        var color: SlowRandom
    }

    private let state: UnsafeMutablePointer<State>
    private let bank: ToneBank

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        bank = ToneBank(capacity: Self.partialCount * 2, sampleRate: Float(sampleRate))
        super.init(sampleRate: sampleRate, scratchBlocks: 1, glide: 0.8)

        var events = AudioRNG.stream(seed: seed, 1)
        let ratios: [Float] = [0.5, 1, 2, 3, 4, 6]
        // The lowest two stay near the middle; overtones open out.
        let spread: [Float] = [0, 0.08, 0.2, 0.3, 0.4, 0.5]
        for partial in 0..<Self.partialCount {
            for half in 0..<2 {
                let side = (half + partial) % 2 == 0 ? -spread[partial] : spread[partial]
                bank.tune(
                    partial * 2 + half,
                    frequency: 136.1 * ratios[partial] + (half == 0 ? 0 : 0.3),
                    pan: side,
                    phase: events.unit()
                )
            }
        }
        let drift = SlowRandom(period: 8, blocksPerSecond: blocksPerSecond, rng: &events)
        let color = SlowRandom(period: 5, blocksPerSecond: blocksPerSecond, rng: &events)
        state.initialize(to: State(events: events, drift: drift, color: color))
    }

    deinit {
        state.deallocate()
        bank.deallocate()
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        left.update(repeating: 0, count: n)
        right.update(repeating: 0, count: n)

        let overall = Self.curve(0.32, 0.29, 0.235, character) * (1 + 0.1 * state.pointee.drift.next(&state.pointee.events))
        let color = 1 + 0.18 * state.pointee.color.next(&state.pointee.events)
        for partial in 0..<Self.partialCount {
            let weight: Float = switch partial {
            case 0: Self.curve(0.12, 0.25, 0.32, character)
            case 1: 1
            case 2: Self.curve(0.35, 0.5, 0.8, character) * color
            case 3: Self.curve(0.16, 0.28, 0.5, character) * color
            case 4: Self.curve(0.06, 0.12, 0.26, character) * color
            default: Self.curve(0.03, 0.05, 0.12, character) * color
            }
            // Unequal twins: the slow beat dips but never empties.
            bank.render(partial * 2, level: weight * overall * 0.65, left: left, right: right, count: n)
            bank.render(partial * 2 + 1, level: weight * overall * 0.35, left: left, right: right, count: n)
        }
    }
}
