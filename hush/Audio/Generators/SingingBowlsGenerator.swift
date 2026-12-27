import Foundation

// Five singing bowls, struck softly one at a time and left to ring.
//
// Every partial of a bowl is really two, a fraction of a hertz apart, and
// their slow beating is what makes the sound shimmer. The two halves lean to
// opposite sides, so the shimmer also moves.
nonisolated final class SingingBowlsGenerator: TextureGenerator, @unchecked Sendable {
    private static var bowlCount: Int { @inline(__always) get { 5 } }
    private static var partialCount: Int { @inline(__always) get { 5 } }

    private struct State {
        var events: AudioRNG
        var tickNoise: AudioRNG
        var untilStrike: Float
        var lastBowl = -1
        var tick: Float = 0
        var tickLeft: Float = 0
        var tickRight: Float = 0
        var tickFilter: StateVariableFilter
    }

    private let state: UnsafeMutablePointer<State>
    private let bank: ResonantBank
    private let pans: UnsafeMutablePointer<Float>
    private let tickDecay: Float

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        pans = .allocate(capacity: Self.bowlCount)
        bank = ResonantBank(capacity: Self.bowlCount * Self.partialCount * 2, sampleRate: Float(sampleRate), blockSize: Self.blockSize)
        tickDecay = expf(-1 / (0.006 * Float(sampleRate)))
        super.init(sampleRate: sampleRate, scratchBlocks: 1)

        state.initialize(to: State(
            events: .stream(seed: seed, 1),
            tickNoise: .stream(seed: seed, 2),
            untilStrike: 0.15,
            tickFilter: StateVariableFilter(cutoff: 900, q: 0.8, sampleRate: self.sampleRate)
        ))

        // G3 to A4 on a pentatonic scale: any two sound fine together.
        let pitches: [Float] = [196, 220, 293.66, 329.63, 440]
        let sides: [Float] = [-0.35, 0.3, 0, -0.15, 0.45]
        let ratios: [Float] = [1, 2.96, 5.41, 8.75, 12.56]
        let rings: [Float] = [25, 16, 10, 6, 3]
        let splits: [Float] = [0.35, 0.7, 1.3, 1.9, 2.7]
        for bowl in 0..<Self.bowlCount {
            pans[bowl] = sides[bowl]
            // Bigger bowls ring longer.
            let ring = powf(261.6 / pitches[bowl], 0.4)
            for partial in 0..<Self.partialCount {
                let frequency = pitches[bowl] * ratios[partial]
                let split = splits[partial] * (0.8 + 0.12 * Float(bowl))
                for half in 0..<2 {
                    let lean: Float = half == 0 ? -0.35 : 0.35
                    let angle = (max(-1, min(1, sides[bowl] + lean)) + 1) * Float.pi / 4
                    bank.tune(
                        Self.index(bowl, partial, half),
                        frequency: frequency + (half == 0 ? -split : split) / 2,
                        t60: rings[partial] * ring,
                        attack: partial == 0 ? 0.012 : 0.006,
                        ceiling: 0.36,
                        left: cosf(angle),
                        right: sinf(angle)
                    )
                }
            }
        }
    }

    deinit {
        state.deallocate()
        pans.deallocate()
        bank.deallocate()
    }

    private static func index(_ bowl: Int, _ partial: Int, _ half: Int) -> Int {
        (bowl * partialCount + partial) * 2 + half
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        left.update(repeating: 0, count: n)
        right.update(repeating: 0, count: n)

        state.pointee.untilStrike -= 1 / blocksPerSecond
        if state.pointee.untilStrike <= 0 {
            strike(character)
            state.pointee.untilStrike = state.pointee.events.between(0.6, 1.4) * Self.curve(17, 10, 5, character)
        }
        bank.render(left: left, right: right)
        renderTick(left, right)
    }

    private func strike(_ character: Float) {
        // Never the same bowl twice, nor two neighbors a step apart.
        var bowl = state.pointee.lastBowl
        for _ in 0..<8 {
            let candidate = min(Self.bowlCount - 1, Int(state.pointee.events.unit() * Float(Self.bowlCount)))
            let last = state.pointee.lastBowl
            let isStep = last >= 0 && candidate != last && candidate / 2 == last / 2 && max(candidate, last) < 4
            if candidate != last, !isStep {
                bowl = candidate
                break
            }
        }
        bowl = max(0, bowl)
        state.pointee.lastBowl = bowl

        let force = state.pointee.events.between(0.6, 1) * Self.curve(1, 0.9, 0.75, character)
        for partial in 0..<Self.partialCount {
            // Softer hits wake the upper partials less.
            let brightness = powf(force, 1 + 0.5 * Float(partial))
            let level = Self.level(partial) * brightness * state.pointee.events.between(0.85, 1.15)
            bank.strike(Self.index(bowl, partial, 0), level: level * 0.6)
            bank.strike(Self.index(bowl, partial, 1), level: level * 0.4)
        }
        let angle = (pans[bowl] + 1) * Float.pi / 4
        state.pointee.tick = 0.02 * force * whiteScale
        state.pointee.tickLeft = cosf(angle)
        state.pointee.tickRight = sinf(angle)
    }

    private static func level(_ partial: Int) -> Float {
        switch partial {
        case 0: return 0.58
        case 1: return 0.58 * 0.123
        case 2: return 0.58 * 0.1
        case 3: return 0.58 * 0.045
        default: return 0.58 * 0.025
        }
    }

    /// The felt mallet landing.
    private func renderTick(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        guard state.pointee.tick > 0 else { return }
        let n = Self.blockSize
        var tick = state.pointee.tick
        for i in 0..<n {
            scratch[i] = state.pointee.tickNoise.nextFloat() * tick
            tick *= tickDecay
        }
        state.pointee.tick = tick < 1e-6 ? 0 : tick
        state.pointee.tickFilter.bandpass(scratch, n)
        for i in 0..<n {
            left[i] += scratch[i] * state.pointee.tickLeft
            right[i] += scratch[i] * state.pointee.tickRight
        }
    }
}
