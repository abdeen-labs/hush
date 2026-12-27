import Foundation

// Six metal tubes in a light breeze. Strikes come in short clusters that
// wander between neighboring tubes and fade out as the breeze drops; then a
// pause. Each tube hangs in its own place in the stereo field.
nonisolated final class WindChimesGenerator: TextureGenerator, @unchecked Sendable {
    private static var tubeCount: Int { @inline(__always) get { 6 } }
    private static var partialCount: Int { @inline(__always) get { 4 } }

    private struct State {
        var events: AudioRNG
        var untilStrike: Float
        var strikesLeft = 0
        var force: Float = 1
        var tube = 0
    }

    private let state: UnsafeMutablePointer<State>
    private let bank: ResonantBank

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        // The fundamental is a close pair, for a little life in the tail.
        bank = ResonantBank(capacity: Self.tubeCount * (Self.partialCount + 1), sampleRate: Float(sampleRate), blockSize: Self.blockSize)
        super.init(sampleRate: sampleRate, scratchBlocks: 1)
        state.initialize(to: State(events: .stream(seed: seed, 1), untilStrike: 0.15))

        // G major pentatonic, D5 to D6.
        let pitches: [Float] = [587.33, 659.26, 783.99, 880, 987.77, 1174.66]
        let ratios: [Float] = [1, 2.756, 5.404, 8.933]
        let rings: [Float] = [4, 2, 1, 0.5]
        for tube in 0..<Self.tubeCount {
            let ring = powf(783.99 / pitches[tube], 0.6)
            let side = -0.6 + 1.2 * Float((tube * 5) % Self.tubeCount) / Float(Self.tubeCount - 1)
            let angle = (side + 1) * Float.pi / 4
            for partial in 0...Self.partialCount {
                let isTwin = partial == Self.partialCount
                let mode = isTwin ? 0 : partial
                bank.tune(
                    tube * (Self.partialCount + 1) + partial,
                    frequency: pitches[tube] * ratios[mode] + (isTwin ? 0.9 : 0),
                    t60: rings[mode] * ring,
                    attack: 0.0025,
                    ceiling: 0.4,
                    left: cosf(angle),
                    right: sinf(angle)
                )
            }
        }
    }

    deinit {
        state.deallocate()
        bank.deallocate()
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        left.update(repeating: 0, count: Self.blockSize)
        right.update(repeating: 0, count: Self.blockSize)

        state.pointee.untilStrike -= 1 / blocksPerSecond
        if state.pointee.untilStrike <= 0 { strike(character) }
        bank.render(left: left, right: right)
    }

    private func strike(_ character: Float) {
        var rng = state.pointee.events
        if state.pointee.strikesLeft == 0 {
            // A new breath of wind.
            state.pointee.strikesLeft = 1 + Int(rng.unit() * Self.curve(3, 5, 7, character))
            state.pointee.force = rng.between(0.55, 1)
            state.pointee.tube = min(Self.tubeCount - 1, Int(rng.unit() * Float(Self.tubeCount)))
        } else {
            let step = 1 + Int(rng.unit() * 2)
            let next = state.pointee.tube + (rng.unit() < 0.5 ? -step : step)
            // Reflect at the ends so the clapper never leaves the ring.
            state.pointee.tube = next < 0 ? -next : (next >= Self.tubeCount ? 2 * (Self.tubeCount - 1) - next : next)
            state.pointee.force *= rng.between(0.6, 1)
        }

        let force = state.pointee.force
        let first = state.pointee.tube * (Self.partialCount + 1)
        for partial in 0...Self.partialCount {
            let isTwin = partial == Self.partialCount
            let mode = isTwin ? 0 : partial
            var level = 0.3 * powf(force, 1 + 0.4 * Float(mode)) * rng.between(0.8, 1.2)
            switch mode {
            case 0: level *= isTwin ? 0.3 : 0.7
            case 1: level *= 0.4
            case 2: level *= 0.16
            default: level *= 0.05
            }
            bank.strike(first + partial, level: level)
        }

        state.pointee.strikesLeft -= 1
        state.pointee.untilStrike = state.pointee.strikesLeft > 0
            ? rng.between(0.06, 0.3)
            : rng.between(0.5, 1.5) * Self.curve(10, 6, 3, character)
        state.pointee.events = rng
    }
}
