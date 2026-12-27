import Foundation

// A fixed set of ringing partials: the bodies of the singing bowls and wind
// chimes. Each partial is a rotating phasor with its own decay. A strike
// feeds energy into partials that may still be ringing, so hitting the same
// bowl twice makes it louder and never restarts the waveform.
//
// Storage is allocated once and freed with `deallocate()`.
nonisolated struct ResonantBank {
    struct Partial {
        fileprivate var cosine: Float = 1
        fileprivate var sine: Float = 0
        fileprivate var x: Float = 1
        fileprivate var y: Float = 0
        fileprivate var level: Float = 0
        fileprivate var pending: Float = 0
        fileprivate var decay: Float = 0
        fileprivate var attack: Float = 1
        fileprivate var ceiling: Float = 0
        fileprivate var left: Float = 0
        fileprivate var right: Float = 0
    }

    /// Below -80 dB a partial costs nothing.
    private static var silence: Float { @inline(__always) get { 1e-4 } }

    let capacity: Int
    private let partials: UnsafeMutablePointer<Partial>
    private let sampleRate: Float
    private let blockSize: Int

    init(capacity: Int, sampleRate: Float, blockSize: Int) {
        self.capacity = capacity
        self.sampleRate = sampleRate
        self.blockSize = blockSize
        partials = .allocate(capacity: capacity)
        partials.initialize(repeating: Partial(), count: capacity)
    }

    func deallocate() {
        partials.deallocate()
    }

    /// `t60` is the seconds to fall 60 dB, `attack` the seconds a strike
    /// takes to bloom, `ceiling` the loudest repeated strikes can build to.
    /// A partial too high for the sample rate stays silent.
    func tune(_ index: Int, frequency: Float, t60: Float, attack: Float, ceiling: Float, left: Float, right: Float) {
        let omega = 2 * Float.pi * frequency / sampleRate
        let blockTime = Float(blockSize) / sampleRate
        partials[index].cosine = cosf(omega)
        partials[index].sine = sinf(omega)
        partials[index].decay = expf(-6.9078 * blockTime / t60)
        partials[index].attack = 1 - expf(-blockTime / attack)
        partials[index].ceiling = frequency < sampleRate * 0.45 ? ceiling : 0
        partials[index].left = left
        partials[index].right = right
    }

    func strike(_ index: Int, level: Float) {
        if partials[index].level == 0, partials[index].pending == 0 {
            // From rest, begin at a zero crossing.
            partials[index].x = 1
            partials[index].y = 0
        }
        let room = max(0, partials[index].ceiling - partials[index].level)
        partials[index].pending = min(partials[index].pending + level, room)
    }

    /// Adds one block of every audible partial.
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        for index in 0..<capacity {
            var p = partials[index]
            guard p.level > 0 || p.pending > 0 else { continue }

            let arriving = p.pending * p.attack
            p.pending -= arriving
            if p.pending < Self.silence * 0.1 { p.pending = 0 }
            var end = p.level * p.decay + arriving
            if end < Self.silence, p.pending == 0 { end = 0 }

            var level = p.level
            let step = (end - level) / Float(blockSize)
            var x = p.x, y = p.y
            let c = p.cosine, s = p.sine, gl = p.left, gr = p.right
            for i in 0..<blockSize {
                let out = y * level
                left[i] += out * gl
                right[i] += out * gr
                level += step
                let nx = x * c - y * s
                y = x * s + y * c
                x = nx
            }
            // Rounding makes the phasor's length creep; pull it back to 1.
            let correction = 1.5 - 0.5 * (x * x + y * y)
            p.x = x * correction
            p.y = y * correction
            p.level = end
            partials[index] = p
        }
    }
}
