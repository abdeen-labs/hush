import Foundation

// A soft held chord, 132 to 396 Hz in the simple ratios 2:3:4:5:6, so nothing
// in it rubs. Each note is a pair of voices a few cents apart that swell and
// fade on their own slow clock. Shimmer opens the overtones and lets in a
// quiet high note on top.
nonisolated final class GlassPadGenerator: TextureGenerator, @unchecked Sendable {
    private static var noteCount: Int { @inline(__always) get { 6 } }
    private static var partialCount: Int { @inline(__always) get { 3 } }

    private struct Note {
        var pitch: Float = 0
        var level: Float = 0
        var phase: Float = 0
        var step: Float = 0
        var pace: SlowRandom
    }

    private struct State {
        var brightness: SlowRandom
        var events: AudioRNG
    }

    private let state: UnsafeMutablePointer<State>
    private let notes: UnsafeMutablePointer<Note>
    private let bank: ToneBank

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        notes = .allocate(capacity: Self.noteCount)
        bank = ToneBank(capacity: Self.noteCount * Self.partialCount * 2, sampleRate: Float(sampleRate))
        super.init(sampleRate: sampleRate, scratchBlocks: 1, glide: 0.8)

        var events = AudioRNG.stream(seed: seed, 1)
        // The last is the high note that Shimmer brings in.
        let pitches: [Float] = [132, 198, 264, 330, 396, 528]
        let decibels: [Float] = [0, -4, -7, -12, -14, -22]
        let rates: [Float] = [0.031, 0.047, 0.059, 0.073, 0.091, 0.107]
        let detune = powf(2, 3 / 1200 as Float)
        for index in 0..<Self.noteCount {
            (notes + index).initialize(to: Note(
                pitch: pitches[index],
                level: powf(10, decibels[index] / 20),
                phase: events.unit() * 2 * Float.pi,
                step: 2 * Float.pi * rates[index] / blocksPerSecond,
                pace: SlowRandom(period: 17, blocksPerSecond: blocksPerSecond, rng: &events)
            ))
            for partial in 0..<Self.partialCount {
                for half in 0..<2 {
                    let shift = half == 0 ? 1 / detune : detune
                    // Alternate which side the sharper voice leans to.
                    let side: Float = (half + index) % 2 == 0 ? -0.3 : 0.3
                    bank.tune(
                        Self.tone(index, partial, half),
                        frequency: pitches[index] * Float(partial + 1) * shift,
                        pan: side,
                        phase: events.unit()
                    )
                }
            }
        }
        state.initialize(to: State(
            brightness: SlowRandom(period: 9, blocksPerSecond: blocksPerSecond, rng: &events),
            events: events
        ))
    }

    deinit {
        state.deallocate()
        notes.deallocate()
        bank.deallocate()
    }

    private static func tone(_ note: Int, _ partial: Int, _ half: Int) -> Int {
        (note * partialCount + partial) * 2 + half
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        left.update(repeating: 0, count: n)
        right.update(repeating: 0, count: n)

        // Where the overtones start to fall away, drifting a little.
        let opening = Self.curve(700, 1500, 3200, character) * (1 + 0.15 * state.pointee.brightness.next(&state.pointee.events))
        let second = Self.curve(0.12, 0.22, 0.42, character)
        let third = Self.curve(0.035, 0.075, 0.2, character)
        let overall = Self.curve(0.13, 0.127, 0.117, character)

        for index in 0..<Self.noteCount {
            var note = notes[index]
            // An uneven pace, so the swells never fall back into step.
            note.phase += note.step * (1 + 0.6 * note.pace.next(&state.pointee.events))
            if note.phase > 2 * Float.pi { note.phase -= 2 * Float.pi }
            // Swells of 3 dB either way.
            var level = note.level * overall * (1 + 0.35 * sinf(note.phase))
            if index == Self.noteCount - 1 { level *= character * 2 }
            notes[index] = note

            for partial in 0..<Self.partialCount {
                let ratio = note.pitch * Float(partial + 1) / opening
                let falloff = 1 / (1 + ratio * ratio * ratio * ratio).squareRoot()
                let weight: Float = partial == 0 ? 1 : (partial == 1 ? second : third)
                let target = level * weight * falloff
                // Unequal, so the pair shimmers without cancelling out.
                bank.render(Self.tone(index, partial, 0), level: target * 1.28, left: left, right: right, count: n)
                bank.render(Self.tone(index, partial, 1), level: target * 0.6, left: left, right: right, count: n)
            }
        }
    }
}
