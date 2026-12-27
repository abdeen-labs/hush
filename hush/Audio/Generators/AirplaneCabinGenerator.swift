import Foundation

// The inside of an airliner at cruise. Two engines carry it: a deep drone
// with its overtones, and far above it the thin whine of the fans. The
// engines turn a hair apart, so everything they do beats slowly. Under them
// sit a rumble through the floor and a little muffled air. Toward the front
// the whine and the air come forward; toward the rear the drone takes over.
nonisolated final class AirplaneCabinGenerator: TextureGenerator, @unchecked Sendable {
    /// One steady engine tone, kept as a rotating phasor.
    private struct Tone {
        var frequency: Float
        var front: Float
        var middle: Float
        var rear: Float
        var left: Float
        var right: Float
        var engine: Int
        var x: Float
        var y: Float
        var level: Float = 0
        var wander: SlowRandom
    }

    private struct Channel {
        var pink = PinkNoiseCore()
        var top = StateVariableFilter()
        var bottom: StateVariableFilter
        var whistle: StateVariableFilter
        var hiss: StateVariableFilter
    }

    private struct State {
        var noise: AudioRNG
        var events: AudioRNG
        var left: Channel
        var right: Channel
        var brown: Float = 0
        var rumbleTop: StateVariableFilter
        var rumbleBottom: StateVariableFilter
        var air: SlowRandom
        var speedOne: SlowRandom
        var speedTwo: SlowRandom
        var gain = VolumeRamp()
    }

    private static var toneCount: Int { @inline(__always) get { 16 } }

    private let state: UnsafeMutablePointer<State>
    private let tones: UnsafeMutablePointer<Tone>
    private let brownPole: Float
    private let brownGain: Float

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        tones = .allocate(capacity: Self.toneCount)
        // Brown noise: white through one pole at 30 Hz, level the same at
        // any sample rate.
        let coefficient = 1 - expf(-2 * Float.pi * 30 / Float(sampleRate))
        brownPole = coefficient
        brownGain = 1 / (coefficient / (2 - coefficient)).squareRoot()
        super.init(sampleRate: sampleRate, scratchBlocks: 3, glide: 0.8)

        let rate = self.sampleRate
        var events = AudioRNG.stream(seed: seed, 2)
        let channel = Channel(
            bottom: StateVariableFilter(cutoff: 90, q: 0.7, sampleRate: rate),
            whistle: StateVariableFilter(cutoff: 1480, q: 9, sampleRate: rate),
            hiss: StateVariableFilter(cutoff: 4200, q: 0.55, sampleRate: rate)
        )

        // Pitch, then level at the front, middle and rear. The overtones
        // carry the drone on speakers too small for its lowest note.
        let parts: [(Float, Float, Float, Float)] = [
            (68, 0.085, 0.12, 0.15),
            (136, 0.050, 0.075, 0.095),
            (163, 0.022, 0.030, 0.036),
            (204, 0.024, 0.034, 0.042),
            (272, 0.012, 0.016, 0.019),
            (1469, 0.0050, 0.0044, 0.0022),
            (3064, 0.0022, 0.0014, 0.0006),
            (4140, 0.0015, 0.0009, 0.0004),
        ]
        for (index, part) in parts.enumerated() {
            // The drone beats every few seconds. The same gap would make the
            // whine flutter, so up there the engines sit closer together.
            let gap: Float = part.0 < 1000 ? 1.0042 : 1.0005
            for engine in 0..<2 {
                // Each engine leans to its own wing, the low notes barely.
                let lean: Float = part.0 < 180 ? 0.1 : 0.45
                let angle = ((engine == 0 ? -lean : lean) + 1) * Float.pi / 4
                let phase = events.unit() * 2 * Float.pi
                (tones + index * 2 + engine).initialize(to: Tone(
                    frequency: part.0 * (engine == 0 ? 1 : gap),
                    front: part.1, middle: part.2, rear: part.3,
                    left: cosf(angle), right: sinf(angle),
                    engine: engine,
                    x: cosf(phase), y: sinf(phase),
                    wander: SlowRandom(period: part.0 < 1000 ? 5 : 2.2, blocksPerSecond: blocksPerSecond, rng: &events)
                ))
            }
        }

        state.initialize(to: State(
            noise: .stream(seed: seed, 1),
            events: events,
            left: channel,
            right: channel,
            rumbleTop: StateVariableFilter(cutoff: 190, q: 0.6, sampleRate: rate),
            rumbleBottom: StateVariableFilter(cutoff: 55, q: 0.7, sampleRate: rate),
            air: SlowRandom(period: 9, blocksPerSecond: blocksPerSecond, rng: &events),
            speedOne: SlowRandom(period: 11, blocksPerSecond: blocksPerSecond, rng: &events),
            speedTwo: SlowRandom(period: 13, blocksPerSecond: blocksPerSecond, rng: &events)
        ))
    }

    deinit {
        state.deallocate()
        tones.deallocate()
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        let rumble = scratch, whistle = scratch + n, hiss = scratch + 2 * n

        // Air through the cabin wall: only its dull part gets in.
        let top = Self.curve(520, 400, 300, character)
        let airGain: Float = 0.85
        let whistleGain = Self.curve(0.10, 0.07, 0.035, character)
        let hissGain = Self.curve(0.075, 0.05, 0.03, character)
        state.pointee.noise.fillPink(left, n, core: &state.pointee.left.pink)
        state.pointee.noise.fillPink(right, n, core: &state.pointee.right.pink)
        Self.blend(left, right, 0.3)
        air(&state.pointee.left, left, whistle, hiss, top: top, gain: airGain, whistleGain: whistleGain, hissGain: hissGain)
        air(&state.pointee.right, right, whistle, hiss, top: top, gain: airGain, whistleGain: whistleGain, hissGain: hissGain)

        state.pointee.noise.fillWhite(rumble, n, gain: brownGain)
        var brown = state.pointee.brown
        for i in 0..<n {
            brown += (rumble[i] - brown) * brownPole
            rumble[i] = brown
        }
        state.pointee.brown = brown
        state.pointee.rumbleTop.lowpass(rumble, n)
        state.pointee.rumbleBottom.highpass(rumble, n)
        let rumbleGain = Self.curve(0.17, 0.20, 0.23, character)
        for i in 0..<n {
            left[i] += rumble[i] * rumbleGain
            right[i] += rumble[i] * rumbleGain
        }

        engines(left, right, character)

        // The air is never quite even: half a decibel either way.
        let drift = 1 + 0.06 * state.pointee.air.next(&state.pointee.events)
        var (gain, step) = state.pointee.gain.step(toward: Self.curve(1.45, 1.42, 1.36, character) * drift, frameCount: n)
        for i in 0..<n {
            left[i] *= gain
            right[i] *= gain
            gain += step
        }
    }

    private func engines(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ character: Float) {
        let n = Self.blockSize
        // Autothrottle: each engine's speed wanders by a few hundredths of
        // a percent.
        let speedOne = 1 + 0.0004 * state.pointee.speedOne.next(&state.pointee.events)
        let speedTwo = 1 + 0.0004 * state.pointee.speedTwo.next(&state.pointee.events)
        for index in 0..<Self.toneCount {
            var tone = tones[index]
            let omega = 2 * Float.pi * tone.frequency * (tone.engine == 0 ? speedOne : speedTwo) / sampleRate
            let c = cosf(omega), s = sinf(omega)
            let depth: Float = tone.frequency < 1000 ? 0.12 : 0.3
            let target = Self.curve(tone.front, tone.middle, tone.rear, character)
                * (1 + depth * tone.wander.next(&state.pointee.events))
            var level = tone.level
            let step = (target - level) / Float(n)
            var x = tone.x, y = tone.y
            let gl = tone.left, gr = tone.right
            for i in 0..<n {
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
            tone.x = x * correction
            tone.y = y * correction
            tone.level = target
            tones[index] = tone
        }
    }

    private func air(_ channel: inout Channel, _ buffer: UnsafeMutablePointer<Float>, _ whistle: UnsafeMutablePointer<Float>, _ hiss: UnsafeMutablePointer<Float>, top: Float, gain: Float, whistleGain: Float, hissGain: Float) {
        let n = Self.blockSize
        channel.bottom.highpass(buffer, n)
        // A breath of noise around the fan's pitch keeps the whine from
        // sounding like a test tone.
        whistle.update(from: buffer, count: n)
        hiss.update(from: buffer, count: n)
        channel.hiss.lowpass(hiss, n)
        channel.whistle.bandpass(whistle, n)
        channel.top.set(cutoff: top, q: 0.55, sampleRate: sampleRate)
        channel.top.lowpass(buffer, n)
        // Subtracted, because the muffled air arrives upside down up there and
        // adding would carve a hole just under the whine.
        for i in 0..<n { buffer[i] = buffer[i] * gain - whistle[i] * whistleGain - hiss[i] * hissGain }
    }
}
