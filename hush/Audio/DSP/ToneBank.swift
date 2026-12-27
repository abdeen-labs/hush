import Foundation

// A fixed set of steady sines, each with its own pitch, level and place.
// Levels are given once per block and ramped across it, so a texture can
// breathe without clicks. Rotating phasors: no sine is evaluated per sample.
//
// Storage is allocated once and freed with `deallocate()`.
nonisolated struct ToneBank {
    private struct Tone {
        var cosine: Float = 1
        var sine: Float = 0
        var x: Float = 1
        var y: Float = 0
        var level: Float = -1
        var left: Float = 0
        var right: Float = 0
    }

    let capacity: Int
    private let tones: UnsafeMutablePointer<Tone>
    private let sampleRate: Float

    init(capacity: Int, sampleRate: Float) {
        self.capacity = capacity
        self.sampleRate = sampleRate
        tones = .allocate(capacity: capacity)
        tones.initialize(repeating: Tone(), count: capacity)
    }

    func deallocate() {
        tones.deallocate()
    }

    /// `pan` runs from -1 (left) to 1 (right) at equal power. `phase` is in
    /// turns, and keeps a stack of sines from all peaking at once.
    func tune(_ index: Int, frequency: Float, pan: Float, phase: Float) {
        let omega = 2 * Float.pi * frequency / sampleRate
        let angle = (pan + 1) * Float.pi / 4
        tones[index].cosine = cosf(omega)
        tones[index].sine = sinf(omega)
        tones[index].x = cosf(2 * Float.pi * phase)
        tones[index].y = sinf(2 * Float.pi * phase)
        tones[index].left = 1.41421356 * cosf(angle)
        tones[index].right = 1.41421356 * sinf(angle)
    }

    /// Adds `count` samples of one tone, ending at `level`.
    func render(_ index: Int, level: Float, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) {
        var tone = tones[index]
        if tone.level < 0 { tone.level = level }
        var gain = tone.level
        let step = (level - gain) / Float(count)
        var x = tone.x, y = tone.y
        let c = tone.cosine, s = tone.sine, gl = tone.left, gr = tone.right
        for i in 0..<count {
            let out = y * gain
            left[i] += out * gl
            right[i] += out * gr
            gain += step
            let next = x * c - y * s
            y = x * s + y * c
            x = next
        }
        // Rounding makes the phasor's length creep; pull it back to 1.
        let correction = 1.5 - 0.5 * (x * x + y * y)
        tone.x = x * correction
        tone.y = y * correction
        tone.level = level
        tones[index] = tone
    }
}

/// How far a tone is held back for its pitch. The ear hears a steady high
/// sine as much louder and sharper than a low one, so pitches above 528 Hz
/// ease off, smoothly and by at most 12 dB; 528 Hz and below are untouched.
nonisolated enum ToneLoudness {
    static func gain(at frequency: Float) -> Float {
        guard frequency > 528 else { return 1 }
        let octaves = log2f(frequency / 528)
        let decibels = min(12, 7.5 * octaves * octaves / (octaves + 0.3))
        return powf(10, -decibels / 20)
    }
}
