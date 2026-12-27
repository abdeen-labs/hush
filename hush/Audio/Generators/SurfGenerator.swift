import Foundation

// Surf: waves that build, break and drain away, each with its own length,
// height and drift across the stereo field.
//
// A wave is pink noise whose lowpass opens as it rises, so it brightens as it
// breaks. Foam, a soft high hiss, follows each crest and outlasts it. A quiet
// low floor keeps the sea present between waves.
nonisolated final class SurfGenerator: TextureGenerator, @unchecked Sendable {
    private static var waveCount: Int { @inline(__always) get { 4 } }

    private struct Wave {
        var isActive = false
        var age: Float = 0
        var rise: Float = 1
        var crest: Float = 0
        var fall: Float = 1
        var height: Float = 0
        var foamHeight: Float = 0
        var pan: Float = 0
        var panDrift: Float = 0
        /// Smoothed, so nothing about a wave can jump.
        var level: Float = 0
        var foam: Float = 0
        var gainLeft = VolumeRamp()
        var gainRight = VolumeRamp()
        var lowpassLeft = StateVariableFilter()
        var lowpassRight = StateVariableFilter()
    }

    private struct Channel {
        var pink = PinkNoiseCore()
        var body: StateVariableFilter
        var foamHighpass: StateVariableFilter
        var foamLowpass: StateVariableFilter
        var foamGain = VolumeRamp()
    }

    private struct State {
        var noise: AudioRNG
        var events: AudioRNG
        var left: Channel
        var right: Channel
        var floor: StateVariableFilter
        var floorBottom: StateVariableFilter
        var floorPink = PinkNoiseCore()
        var floorSwell: SlowRandom
        var floorGain = VolumeRamp()
        var churn: SlowRandom
        var untilWave: Float
    }

    private let state: UnsafeMutablePointer<State>
    private let waves: UnsafeMutablePointer<Wave>

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        waves = .allocate(capacity: Self.waveCount)
        super.init(sampleRate: sampleRate, scratchBlocks: 5, glide: 0.8)

        let rate = self.sampleRate
        var events = AudioRNG.stream(seed: seed, 2)
        let channel = Channel(
            body: StateVariableFilter(cutoff: 180, q: 0.6, sampleRate: rate),
            foamHighpass: StateVariableFilter(cutoff: 2200, q: 0.6, sampleRate: rate),
            foamLowpass: StateVariableFilter(cutoff: 7000, q: 0.6, sampleRate: rate)
        )
        state.initialize(to: State(
            noise: .stream(seed: seed, 1),
            events: events,
            left: channel,
            right: channel,
            floor: StateVariableFilter(cutoff: 260, q: 0.6, sampleRate: rate),
            floorBottom: StateVariableFilter(cutoff: 45, q: 0.7, sampleRate: rate),
            floorSwell: SlowRandom(period: 5, blocksPerSecond: blocksPerSecond, rng: &events),
            churn: SlowRandom(period: 0.11, blocksPerSecond: blocksPerSecond, rng: &events),
            untilWave: 0
        ))
        waves.initialize(repeating: Wave(), count: Self.waveCount)
    }

    deinit {
        state.deallocate()
        waves.deallocate()
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        let pinkLeft = scratch, pinkRight = scratch + n
        let bodyLeft = scratch + 2 * n, bodyRight = scratch + 3 * n, floor = scratch + 4 * n
        let blockTime = 1 / blocksPerSecond

        state.pointee.untilWave -= blockTime
        if state.pointee.untilWave <= 0 {
            startWave(character)
            state.pointee.untilWave = state.pointee.events.between(0.65, 1.35) * Self.curve(9.5, 7.5, 5, character)
        }

        // The floor sits in both ears alike: low sound has no side.
        state.pointee.noise.fillPink(floor, n, core: &state.pointee.floorPink)
        state.pointee.floor.lowpass(floor, n)
        state.pointee.floorBottom.highpass(floor, n)
        let floorTarget = Self.curve(0.62, 0.5, 0.42, character) * (1 + 0.2 * state.pointee.floorSwell.next(&state.pointee.events))
        var (floorGain, floorStep) = state.pointee.floorGain.step(toward: floorTarget, frameCount: n)
        for i in 0..<n {
            left[i] = floor[i] * floorGain
            right[i] = left[i]
            floorGain += floorStep
        }

        state.pointee.noise.fillPink(pinkLeft, n, core: &state.pointee.left.pink)
        state.pointee.noise.fillPink(pinkRight, n, core: &state.pointee.right.pink)
        Self.blend(pinkLeft, pinkRight, 0.35)
        state.pointee.left.body.highpass(pinkLeft, n)
        state.pointee.right.body.highpass(pinkRight, n)

        // Broken water is uneven: a fast, shallow churn on wave and foam.
        let churn = 1 + 0.09 * state.pointee.churn.next(&state.pointee.events)
        let opening = Self.curve(2300, 3400, 5000, character)
        let smoothing = 1 - expf(-blockTime / 0.12)
        var foamLeft: Float = 0.022, foamRight: Float = 0.022

        for index in 0..<Self.waveCount where waves[index].isActive {
            var wave = waves[index]
            wave.age += blockTime
            wave.level += (Self.shape(wave) - wave.level) * smoothing
            let sinceBreak = wave.age - wave.rise
            // Foam blooms as the wave breaks and outlives it.
            let foamTarget = sinceBreak < 0 ? 0 : (1 - expf(-sinceBreak / 0.4)) * expf(-sinceBreak / 2.8)
            wave.foam += (foamTarget - wave.foam) * smoothing
            if sinceBreak > 1, wave.level < 0.002, wave.foam < 0.002 {
                wave.isActive = false
                wave.level = 0
                wave.foam = 0
            }

            let angle = (max(-0.45, min(0.45, wave.pan + wave.panDrift * wave.age)) + 1) * Float.pi / 4
            let panLeft = cosf(angle) * 1.414, panRight = sinf(angle) * 1.414
            let body = wave.level * wave.height * churn
            var (gainLeft, stepLeft) = wave.gainLeft.step(toward: body * panLeft, frameCount: n)
            var (gainRight, stepRight) = wave.gainRight.step(toward: body * panRight, frameCount: n)
            let cutoff = 260 + opening * wave.level * wave.level
            wave.lowpassLeft.set(cutoff: cutoff, q: 0.7, sampleRate: sampleRate)
            wave.lowpassRight.set(cutoff: cutoff, q: 0.7, sampleRate: sampleRate)
            bodyLeft.update(from: pinkLeft, count: n)
            bodyRight.update(from: pinkRight, count: n)
            wave.lowpassLeft.lowpass(bodyLeft, n)
            wave.lowpassRight.lowpass(bodyRight, n)
            for i in 0..<n {
                left[i] += bodyLeft[i] * gainLeft
                right[i] += bodyRight[i] * gainRight
                gainLeft += stepLeft
                gainRight += stepRight
            }
            foamLeft += wave.foam * wave.foamHeight * panLeft * churn
            foamRight += wave.foam * wave.foamHeight * panRight * churn
            waves[index] = wave
        }

        state.pointee.noise.fillWhite(bodyLeft, n, gain: whiteScale)
        state.pointee.noise.fillWhite(bodyRight, n, gain: whiteScale)
        state.pointee.left.foamHighpass.highpass(bodyLeft, n)
        state.pointee.right.foamHighpass.highpass(bodyRight, n)
        state.pointee.left.foamLowpass.lowpass(bodyLeft, n)
        state.pointee.right.foamLowpass.lowpass(bodyRight, n)
        var (gainLeft, stepLeft) = state.pointee.left.foamGain.step(toward: foamLeft, frameCount: n)
        var (gainRight, stepRight) = state.pointee.right.foamGain.step(toward: foamRight, frameCount: n)
        for i in 0..<n {
            left[i] += bodyLeft[i] * gainLeft
            right[i] += bodyRight[i] * gainRight
            gainLeft += stepLeft
            gainRight += stepRight
        }
    }

    private func startWave(_ character: Float) {
        var slot = 0
        while slot < Self.waveCount, waves[slot].isActive { slot += 1 }
        guard slot < Self.waveCount else { return }
        var wave = waves[slot]
        let size = state.pointee.events.between(0.68, 1)
        wave.isActive = true
        wave.age = 0
        wave.rise = state.pointee.events.between(2, 4) * Self.curve(1.25, 1, 0.8, character)
        wave.crest = state.pointee.events.between(0.3, 1)
        wave.fall = state.pointee.events.between(2, 3)
        wave.height = size * Self.curve(3.2, 2.65, 2.25, character)
        wave.foamHeight = size * Self.curve(0.13, 0.17, 0.2, character)
        wave.pan = state.pointee.events.between(-0.4, 0.4)
        wave.panDrift = state.pointee.events.between(-0.05, 0.05)
        waves[slot] = wave
    }

    /// Builds with the square of time, holds a moment, drains exponentially.
    private static func shape(_ wave: Wave) -> Float {
        if wave.age < wave.rise {
            let t = wave.age / wave.rise
            return t * t
        }
        let after = wave.age - wave.rise - wave.crest
        return after <= 0 ? 1 : expf(-after / wave.fall)
    }
}
