import Foundation

// Two-pole state variable filter (trapezoidal integration). It stays stable
// while its cutoff moves, which is what the surf, gust and fan textures need:
// a biquad's coefficients can't be swept without ringing.
//
// Block methods run in place on a caller-owned buffer and keep the filter
// state in locals for the length of the loop. Value type, used only on the
// render thread.
nonisolated struct StateVariableFilter {
    private var k: Float = 1
    private var a1: Float = 1
    private var a2: Float = 0
    private var a3: Float = 0
    private var ic1: Float = 0
    private var ic2: Float = 0

    init() {}

    init(cutoff: Float, q: Float, sampleRate: Float) {
        set(cutoff: cutoff, q: q, sampleRate: sampleRate)
    }

    /// Retunes without touching the state, so a sweep never clicks.
    mutating func set(cutoff: Float, q: Float, sampleRate: Float) {
        let limited = min(max(cutoff, 5), sampleRate * 0.45)
        let g = tanf(Float.pi * limited / sampleRate)
        k = 1 / q
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    mutating func lowpass(_ buffer: UnsafeMutablePointer<Float>, _ count: Int) {
        var s1 = ic1, s2 = ic2
        let a1 = a1, a2 = a2, a3 = a3
        for i in 0..<count {
            let v3 = buffer[i] - s2
            let v1 = a1 * s1 + a2 * v3
            let v2 = s2 + a2 * s1 + a3 * v3
            s1 = 2 * v1 - s1
            s2 = 2 * v2 - s2
            buffer[i] = v2
        }
        store(s1, s2)
    }

    /// Unity gain at the center frequency.
    mutating func bandpass(_ buffer: UnsafeMutablePointer<Float>, _ count: Int) {
        var s1 = ic1, s2 = ic2
        let k = k, a1 = a1, a2 = a2, a3 = a3
        for i in 0..<count {
            let v3 = buffer[i] - s2
            let v1 = a1 * s1 + a2 * v3
            let v2 = s2 + a2 * s1 + a3 * v3
            s1 = 2 * v1 - s1
            s2 = 2 * v2 - s2
            buffer[i] = k * v1
        }
        store(s1, s2)
    }

    mutating func highpass(_ buffer: UnsafeMutablePointer<Float>, _ count: Int) {
        var s1 = ic1, s2 = ic2
        let k = k, a1 = a1, a2 = a2, a3 = a3
        for i in 0..<count {
            let x = buffer[i]
            let v3 = x - s2
            let v1 = a1 * s1 + a2 * v3
            let v2 = s2 + a2 * s1 + a3 * v3
            s1 = 2 * v1 - s1
            s2 = 2 * v2 - s2
            buffer[i] = x - k * v1 - v2
        }
        store(s1, s2)
    }

    /// Denormals are flushed once per block: a filter fed by sparse events
    /// decays toward zero between them.
    private mutating func store(_ s1: Float, _ s2: Float) {
        ic1 = abs(s1) < 1e-15 ? 0 : s1
        ic2 = abs(s2) < 1e-15 ? 0 : s2
    }
}
