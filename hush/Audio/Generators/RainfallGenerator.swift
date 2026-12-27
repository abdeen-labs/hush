import Foundation

// Rainfall, from a drizzle to a downpour.
//
// Three layers: a wide pink bed (the thousands of drops too far off to tell
// apart), single drops as very short noise bursts through a handful of shared
// resonances, and the odd soft plink where one lands in water. Most drops are
// faint and a few are close; equal ones would sound like frying.
nonisolated final class RainfallGenerator: TextureGenerator, @unchecked Sendable {
    private static var busCount: Int { @inline(__always) get { 6 } }
    private static var dropCount: Int { @inline(__always) get { 24 } }
    private static var plinkCount: Int { @inline(__always) get { 4 } }

    private struct Drop {
        var level: Float = 0
        var decay: Float = 0
        var rise: Float = 0
        var riseStep: Float = 0
        var delay = 0
        var bus = 0
        var left: Float = 0
        var right: Float = 0
    }

    private struct Plink {
        var level: Float = 0
        var decay: Float = 0
        var phase: Float = 0
        var increment: Float = 0
        var sweep: Float = 1
        var left: Float = 0
        var right: Float = 0
    }

    private struct Channel {
        var pink = PinkNoiseCore()
        var highpass: StateVariableFilter
        var lowpass = StateVariableFilter()
    }

    private struct State {
        var bedNoise: AudioRNG
        var dropNoise: AudioRNG
        var events: AudioRNG
        var left: Channel
        var right: Channel
        var swell: SlowRandom
        var bedGain = VolumeRamp()
        var untilDrop: Float = 0
        var untilPlink: Float
    }

    private let state: UnsafeMutablePointer<State>
    private let buses: UnsafeMutablePointer<StateVariableFilter>
    private let drops: UnsafeMutablePointer<Drop>
    private let plinks: UnsafeMutablePointer<Plink>

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        buses = .allocate(capacity: Self.busCount * 2)
        drops = .allocate(capacity: Self.dropCount)
        plinks = .allocate(capacity: Self.plinkCount)
        super.init(sampleRate: sampleRate, scratchBlocks: Self.busCount * 2)

        let rate = self.sampleRate
        var events = AudioRNG.stream(seed: seed, 3)
        let channel = Channel(highpass: StateVariableFilter(cutoff: 280, q: 0.6, sampleRate: rate))
        state.initialize(to: State(
            bedNoise: .stream(seed: seed, 1),
            dropNoise: .stream(seed: seed, 2),
            events: events,
            left: channel,
            right: channel,
            swell: SlowRandom(period: 6, blocksPerSecond: blocksPerSecond, rng: &events),
            untilPlink: 0.4 * rate
        ))
        for bus in 0..<Self.busCount {
            // 1.2 to 6.5 kHz in even musical steps, broader toward the top.
            let place = Float(bus) / Float(Self.busCount - 1)
            let filter = StateVariableFilter(cutoff: 1200 * powf(5.4, place), q: 2.2 - 1.1 * place, sampleRate: rate)
            (buses + bus * 2).initialize(to: filter)
            (buses + bus * 2 + 1).initialize(to: filter)
        }
        drops.initialize(repeating: Drop(), count: Self.dropCount)
        plinks.initialize(repeating: Plink(), count: Self.plinkCount)
    }

    deinit {
        state.deallocate()
        buses.deallocate()
        drops.deallocate()
        plinks.deallocate()
    }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        renderBed(left, right, character)
        startDrops(character)
        renderDrops(left, right, level: Self.curve(4, 2.7, 2, character))
        startPlinks(character)
        renderPlinks(left, right)
    }

    private func renderBed(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ character: Float) {
        let n = Self.blockSize
        let cutoff = Self.curve(5200, 6500, 8200, character)
        state.pointee.bedNoise.fillPink(left, n, core: &state.pointee.left.pink)
        state.pointee.bedNoise.fillPink(right, n, core: &state.pointee.right.pink)
        Self.blend(left, right, 0.2)
        state.pointee.left.highpass.highpass(left, n)
        state.pointee.right.highpass.highpass(right, n)
        state.pointee.left.lowpass.set(cutoff: cutoff, q: 0.6, sampleRate: sampleRate)
        state.pointee.right.lowpass.set(cutoff: cutoff, q: 0.6, sampleRate: sampleRate)
        state.pointee.left.lowpass.lowpass(left, n)
        state.pointee.right.lowpass.lowpass(right, n)

        // About a decibel and a half of drift, as sheets of rain pass over.
        let swell = 1 + 0.17 * state.pointee.swell.next(&state.pointee.events)
        let target = Self.curve(1.22, 1.2, 1.35, character) * swell
        var (gain, step) = state.pointee.bedGain.step(toward: target, frameCount: n)
        for i in 0..<n {
            left[i] *= gain
            right[i] *= gain
            gain += step
        }
    }

    private func startDrops(_ character: Float) {
        // 30 a second up to 600.
        let mean = sampleRate / (30 * powf(20, character))
        while state.pointee.untilDrop < Float(Self.blockSize) {
            let delay = Int(state.pointee.untilDrop)
            state.pointee.untilDrop += state.pointee.events.wait(mean: mean)
            startDrop(delay: delay)
        }
        state.pointee.untilDrop -= Float(Self.blockSize)
    }

    private func startDrop(delay: Int) {
        // All 24 busy: skip this one. Nobody misses a drop in a downpour.
        var slot = 0
        while slot < Self.dropCount, drops[slot].level > 0 { slot += 1 }
        guard slot < Self.dropCount else { return }
        let size = state.pointee.events.unit()
        let bus = Int(state.pointee.events.unit() * Float(Self.busCount))
        let pan = state.pointee.events.unit() * Float.pi / 2
        let seconds = state.pointee.events.between(0.001, 0.007) * (1.3 - 0.12 * Float(bus))
        var drop = Drop()
        // High drops are softer: closeness should not turn into hiss.
        drop.level = (0.05 + 0.75 * size * size * size) * (1.25 - 0.13 * Float(bus)) * whiteScale
        drop.decay = expf(-1 / (seconds * sampleRate))
        drop.riseStep = 1 / (0.0004 * sampleRate)
        drop.delay = delay
        drop.bus = bus
        drop.left = cosf(pan)
        drop.right = sinf(pan)
        drops[slot] = drop
    }

    private func renderDrops(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, level: Float) {
        let n = Self.blockSize
        scratch.update(repeating: 0, count: n * Self.busCount * 2)
        var rng = state.pointee.dropNoise
        for index in 0..<Self.dropCount where drops[index].level > 0 {
            var drop = drops[index]
            let busLeft = scratch + drop.bus * 2 * n
            let busRight = busLeft + n
            for i in drop.delay..<n {
                drop.rise = min(1, drop.rise + drop.riseStep)
                let x = rng.nextFloat() * drop.level * drop.rise
                busLeft[i] += x * drop.left
                busRight[i] += x * drop.right
                drop.level *= drop.decay
            }
            drop.delay = 0
            if drop.level < 0.0005 { drop.level = 0 }
            drops[index] = drop
        }
        state.pointee.dropNoise = rng

        for bus in 0..<Self.busCount {
            let busLeft = scratch + bus * 2 * n
            let busRight = busLeft + n
            buses[bus * 2].bandpass(busLeft, n)
            buses[bus * 2 + 1].bandpass(busRight, n)
            for i in 0..<n {
                left[i] += busLeft[i] * level
                right[i] += busRight[i] * level
            }
        }
    }

    private func startPlinks(_ character: Float) {
        state.pointee.untilPlink -= Float(Self.blockSize)
        guard state.pointee.untilPlink <= 0 else { return }
        // Rare on purpose. Many of these stop sounding like water.
        state.pointee.untilPlink = state.pointee.events.wait(mean: sampleRate / Self.curve(0.5, 1.5, 3, character))
        var slot = 0
        while slot < Self.plinkCount, plinks[slot].level > 0 { slot += 1 }
        guard slot < Self.plinkCount else { return }
        let size = state.pointee.events.unit()
        let seconds = state.pointee.events.between(0.005, 0.014)
        let pan = state.pointee.events.between(0.15, 0.85) * Float.pi / 2
        var plink = Plink()
        plink.level = 0.015 + 0.05 * size * size
        plink.decay = expf(-1 / (seconds * sampleRate))
        plink.increment = 2 * Float.pi * state.pointee.events.between(1100, 2800) / sampleRate
        // A closing bubble rises 10 to 30% in pitch over its life.
        plink.sweep = powf(state.pointee.events.between(1.1, 1.3), 1 / (4 * seconds * sampleRate))
        plink.left = cosf(pan)
        plink.right = sinf(pan)
        plinks[slot] = plink
    }

    private func renderPlinks(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        for index in 0..<Self.plinkCount where plinks[index].level > 0 {
            var plink = plinks[index]
            for i in 0..<Self.blockSize {
                let out = sinf(plink.phase) * plink.level
                left[i] += out * plink.left
                right[i] += out * plink.right
                plink.phase += plink.increment
                plink.increment *= plink.sweep
                plink.level *= plink.decay
            }
            if plink.phase > 2 * Float.pi { plink.phase -= 2 * Float.pi * (plink.phase / (2 * Float.pi)).rounded(.down) }
            if plink.level < 0.00005 { plink.level = 0 }
            plinks[index] = plink
        }
    }
}
