import Foundation

/// A value that wanders smoothly between random targets in -1...1, stepped
/// once per control block. Every leg gets its own length, so the wander has
/// no period the ear can lock on to.
nonisolated struct SlowRandom {
    private let blocksPerSecond: Float
    private let period: Float
    private var from: Float
    private var to: Float
    private var position: Float = 0
    private var step: Float

    /// `period` is the average seconds between targets.
    init(period: Float, blocksPerSecond: Float, rng: inout AudioRNG) {
        self.blocksPerSecond = blocksPerSecond
        self.period = period
        from = rng.nextFloat()
        to = rng.nextFloat()
        step = 1 / (period * blocksPerSecond * rng.between(0.6, 1.4))
    }

    mutating func next(_ rng: inout AudioRNG) -> Float {
        position += step
        if position >= 1 {
            position = 0
            from = to
            to = rng.nextFloat()
            step = 1 / (period * blocksPerSecond * rng.between(0.6, 1.4))
        }
        return from + (to - from) * position * position * (3 - 2 * position)
    }
}

nonisolated extension AudioRNG {
    /// An independent stream for one part of a generator. A seed of 0 keeps
    /// `AudioRNG`'s meaning: start somewhere new every time.
    static func stream(seed: UInt32, _ index: UInt32) -> AudioRNG {
        guard seed != 0 else { return AudioRNG() }
        // xorshift needs well-mixed seeds: neighbors like 1 and 2 start out
        // almost identical.
        var z = seed &+ index &* 0x9E37_79B9
        z = (z ^ (z >> 16)) &* 0x85EB_CA6B
        z = (z ^ (z >> 13)) &* 0xC2B2_AE35
        return AudioRNG(seed: (z ^ (z >> 16)) | 1)
    }

    /// Uniform in 0..<1.
    mutating func unit() -> Float {
        (nextFloat() + 1) * 0.5
    }

    mutating func between(_ low: Float, _ high: Float) -> Float {
        low + (high - low) * unit()
    }

    /// Waiting time until the next of a stream of random events.
    mutating func wait(mean: Float) -> Float {
        -logf(max(unit(), 1e-6)) * mean
    }

    mutating func fillWhite(_ buffer: UnsafeMutablePointer<Float>, _ count: Int, gain: Float) {
        var rng = self
        for i in 0..<count { buffer[i] = rng.nextFloat() * gain }
        self = rng
    }

    mutating func fillPink(_ buffer: UnsafeMutablePointer<Float>, _ count: Int, core: inout PinkNoiseCore) {
        var rng = self
        var pink = core
        for i in 0..<count { buffer[i] = pink.process(rng.nextFloat()) }
        self = rng
        core = pink
    }
}
