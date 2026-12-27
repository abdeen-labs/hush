import Foundation

// A room fan. Mostly moving air: soft lowpassed noise with two broad humps
// from the housing. Under it, barely there, the hum of five blades passing
// and the slight flutter of each turn. Changing speed takes a moment, as a
// real motor does.
nonisolated final class FanGenerator: TextureGenerator, @unchecked Sendable {
    private struct Channel {
        var pink = PinkNoiseCore()
        var highpass: StateVariableFilter
        var lowpass = StateVariableFilter()
        var housing: StateVariableFilter
        var grille: StateVariableFilter
    }

    private struct State {
        var noise: AudioRNG
        var events: AudioRNG
        var left: Channel
        var right: Channel
        var wobble: SlowRandom
        var flutterPhase: Float = 0
        var bladePhase: Float = 0
        var gain = VolumeRamp()
    }

    private let state: UnsafeMutablePointer<State>

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        super.init(sampleRate: sampleRate, scratchBlocks: 2, glide: 1.5)

        let rate = self.sampleRate
        var events = AudioRNG.stream(seed: seed, 2)
        let channel = Channel(
            highpass: StateVariableFilter(cutoff: 60, q: 0.7, sampleRate: rate),
            housing: StateVariableFilter(cutoff: 220, q: 2.5, sampleRate: rate),
            grille: StateVariableFilter(cutoff: 480, q: 1.8, sampleRate: rate)
        )
        state.initialize(to: State(
            noise: .stream(seed: seed, 1),
            events: events,
            left: channel,
            right: channel,
            wobble: SlowRandom(period: 2.5, blocksPerSecond: blocksPerSecond, rng: &events)
        ))
    }

    deinit { state.deallocate() }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        let turns = (600 + 1000 * character) / 60 * (1 + 0.003 * state.pointee.wobble.next(&state.pointee.events))
        let cutoff = 700 + 1300 * character

        state.pointee.noise.fillPink(left, n, core: &state.pointee.left.pink)
        state.pointee.noise.fillPink(right, n, core: &state.pointee.right.pink)
        Self.blend(left, right, 0.45)
        shape(&state.pointee.left, left, cutoff)
        shape(&state.pointee.right, right, cutoff)

        let flutterStep = 2 * Float.pi * turns / sampleRate
        let bladeStep = flutterStep * 5
        var flutter = state.pointee.flutterPhase
        var blade = state.pointee.bladePhase
        var (gain, step) = state.pointee.gain.step(toward: Self.curve(1.6, 1.42, 1.4, character), frameCount: n)
        for i in 0..<n {
            let air = 1 + 0.04 * sinf(flutter)
            let hum = 0.01 * sinf(blade) + 0.005 * sinf(2 * blade) + 0.0025 * sinf(3 * blade)
            left[i] = (left[i] * air + hum) * gain
            right[i] = (right[i] * air + hum) * gain
            flutter += flutterStep
            blade += bladeStep
            gain += step
        }
        if flutter > 2 * Float.pi { flutter -= 2 * Float.pi }
        if blade > 2 * Float.pi { blade -= 2 * Float.pi }
        state.pointee.flutterPhase = flutter
        state.pointee.bladePhase = blade
    }

    private func shape(_ channel: inout Channel, _ buffer: UnsafeMutablePointer<Float>, _ cutoff: Float) {
        let n = Self.blockSize
        let housing = scratch, grille = scratch + n
        channel.highpass.highpass(buffer, n)
        housing.update(from: buffer, count: n)
        grille.update(from: buffer, count: n)
        channel.lowpass.set(cutoff: cutoff, q: 0.6, sampleRate: sampleRate)
        channel.lowpass.lowpass(buffer, n)
        channel.housing.bandpass(housing, n)
        channel.grille.bandpass(grille, n)
        for i in 0..<n { buffer[i] += housing[i] * 0.4 + grille[i] * 0.25 }
    }
}
