import Foundation

// Gusts: wind driven by one slowly wandering speed.
//
// The speed moves everything together, as it does outdoors: stronger wind is
// louder, higher and leafier, and only a strong gust adds a faint hollow
// howl. The right channel hears each gust a moment after the left.
nonisolated final class GustsGenerator: TextureGenerator, @unchecked Sendable {
    private struct Channel {
        var pink = PinkNoiseCore()
        var body = StateVariableFilter()
        var bodyTop = StateVariableFilter()
        var howlLow = StateVariableFilter()
        var howlHigh = StateVariableFilter()
        var leaves: StateVariableFilter
        var leavesTop: StateVariableFilter
        var bodyGain = VolumeRamp()
        var howlGain = VolumeRamp()
        var leavesGain = VolumeRamp()
    }

    private struct State {
        var noise: AudioRNG
        var events: AudioRNG
        var left: Channel
        var right: Channel
        var drift: SlowRandom
        var gust: SlowRandom
        var squall: SlowRandom
        var rumble: StateVariableFilter
        var rumbleBottom: StateVariableFilter
        var rumblePink = PinkNoiseCore()
        var historyIndex = 0
        var hasHistory = false
    }

    private let state: UnsafeMutablePointer<State>
    /// The last 0.3 s of wind speed, for the right channel.
    private let history: UnsafeMutablePointer<Float>
    private let historyCount: Int

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        historyCount = max(1, Int(0.3 * sampleRate) / Self.blockSize)
        history = .allocate(capacity: historyCount)
        super.init(sampleRate: sampleRate, scratchBlocks: 3, glide: 1)

        history.initialize(repeating: 0, count: historyCount)
        let rate = self.sampleRate
        var events = AudioRNG.stream(seed: seed, 2)
        let channel = Channel(
            leaves: StateVariableFilter(cutoff: 3500, q: 0.6, sampleRate: rate),
            leavesTop: StateVariableFilter(cutoff: 8000, q: 0.6, sampleRate: rate)
        )
        state.initialize(to: State(
            noise: .stream(seed: seed, 1),
            events: events,
            left: channel,
            right: channel,
            drift: SlowRandom(period: 7, blocksPerSecond: blocksPerSecond, rng: &events),
            gust: SlowRandom(period: 1.7, blocksPerSecond: blocksPerSecond, rng: &events),
            squall: SlowRandom(period: 0.35, blocksPerSecond: blocksPerSecond, rng: &events),
            rumble: StateVariableFilter(cutoff: 110, q: 0.6, sampleRate: rate),
            rumbleBottom: StateVariableFilter(cutoff: 45, q: 0.7, sampleRate: rate)
        ))
    }

    deinit {
        state.deallocate()
        history.deallocate()
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        let speed = nextSpeed(character)
        if !state.pointee.hasHistory {
            history.update(repeating: speed, count: historyCount)
            state.pointee.hasHistory = true
        }
        let late = history[state.pointee.historyIndex]
        history[state.pointee.historyIndex] = speed
        state.pointee.historyIndex = (state.pointee.historyIndex + 1) % historyCount

        let level = Self.curve(3.45, 3.4, 3.2, character)
        render(&state.pointee.left, into: left, speed: speed, level: level)
        render(&state.pointee.right, into: right, speed: late, level: level)
        Self.blend(left, right, 0.25)

        // Pressure under the wind, the same in both ears.
        let rumble = scratch
        state.pointee.noise.fillPink(rumble, n, core: &state.pointee.rumblePink)
        state.pointee.rumble.lowpass(rumble, n)
        state.pointee.rumbleBottom.highpass(rumble, n)
        for i in 0..<n {
            left[i] += rumble[i] * 0.55
            right[i] += rumble[i] * 0.55
        }
    }

    /// 0 is still air, 1 a hard gust.
    private func nextSpeed(_ character: Float) -> Float {
        let drift = state.pointee.drift.next(&state.pointee.events)
        let gust = state.pointee.gust.next(&state.pointee.events)
        let squall = state.pointee.squall.next(&state.pointee.events)
        let base = 0.42 + drift * Self.curve(0.08, 0.17, 0.22, character) + gust * Self.curve(0.05, 0.17, 0.3, character)
        // Quick buffeting only rides on wind that is already strong.
        let rough = max(0, base - 0.4) * squall * Self.curve(0.1, 0.35, 0.55, character)
        return max(0.05, min(1, base + rough))
    }

    private func render(_ channel: inout Channel, into output: UnsafeMutablePointer<Float>, speed: Float, level: Float) {
        let n = Self.blockSize
        let howl = scratch, howlHigh = scratch + n, leaves = scratch + 2 * n

        state.pointee.noise.fillPink(output, n, core: &channel.pink)
        howl.update(from: output, count: n)
        howlHigh.update(from: output, count: n)

        channel.body.set(cutoff: 150 + 460 * speed, q: 0.8, sampleRate: sampleRate)
        channel.bodyTop.set(cutoff: 1100 + 2200 * speed, q: 0.6, sampleRate: sampleRate)
        channel.body.bandpass(output, n)
        channel.bodyTop.lowpass(output, n)
        var (gain, step) = channel.bodyGain.step(toward: (0.35 + 1.5 * speed * speed) * level, frameCount: n)
        for i in 0..<n {
            output[i] *= gain
            gain += step
        }

        // Wide enough to stay a breath; a sharper resonance whistles.
        let over = max(0, speed - 0.5) * 2
        channel.howlLow.set(cutoff: 320 + 170 * speed, q: 16, sampleRate: sampleRate)
        channel.howlHigh.set(cutoff: 560 + 380 * speed, q: 20, sampleRate: sampleRate)
        channel.howlLow.bandpass(howl, n)
        channel.howlHigh.bandpass(howlHigh, n)
        (gain, step) = channel.howlGain.step(toward: over * over * 0.9 * level, frameCount: n)
        for i in 0..<n {
            output[i] += (howl[i] + howlHigh[i] * 0.6) * gain
            gain += step
        }

        state.pointee.noise.fillWhite(leaves, n, gain: whiteScale)
        channel.leaves.highpass(leaves, n)
        channel.leavesTop.lowpass(leaves, n)
        (gain, step) = channel.leavesGain.step(toward: speed * speed * speed * 0.07 * level, frameCount: n)
        for i in 0..<n {
            output[i] += leaves[i] * gain
            gain += step
        }
    }
}
