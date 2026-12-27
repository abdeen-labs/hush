import Foundation
import Synchronization

// Moves one layer around the listener: Sway leans it slowly from side to
// side, Orbit takes it in a circle, passing behind.
//
// On headphones a position is built from what a head does to sound: the far
// ear hears it later (up to 0.6 ms), quieter and duller, and anything behind
// is a little darker and softer. On speakers those cues only smear the sound,
// so there it is a gentler change of level. The deep end stays in the middle
// either way, since low sound has no side.
//
// Works in place on whatever stereo sound it is given. Every cue is written
// so that "no motion" is exactly the untouched signal; turning motion on, off
// or over to the other kind glides through that point and cannot click. When
// still, `process` returns after one atomic load.
//
// Storage is allocated once. No allocation, locks or reference counting while
// rendering.
nonisolated final class LayerMotionProcessor: @unchecked Sendable {
    private struct Channel {
        var low: Float = 0
        var shade: Float = 0
        var back: Float = 0
    }

    /// Everything that varies with position; ramped across each block.
    private struct Cues {
        var gain: Float = 1
        var delay: Float = 0
        var shade: Float = 0
    }

    private struct State {
        var isAwake = false
        var hasRendered = false
        // How far into each kind of motion we are, 0...1.
        var sway: Float = 0
        var orbit: Float = 0
        var headphones: Float = 0
        var swayPhase: Float = 0
        var orbitPhase: Float = 0
        var left = Channel()
        var right = Channel()
        var cuesLeft = Cues()
        var cuesRight = Cues()
        var back: Float = 0
        var side: Float = 1
        var level: Float = 1
        // Running power of the middle and the sides of the image.
        var middlePower: Float = 0
        var sidePower: Float = 0
        var writeIndex = 0
    }

    private static var blockSize: Int { @inline(__always) get { 32 } }
    private static var pi2: Float { @inline(__always) get { 2 * Float.pi } }
    /// Holds 0.6 ms up to 384 kHz. A power of two, so the index can wrap by mask.
    private static var delayCapacity: Int { @inline(__always) get { 512 } }

    private let mode = Atomic<UInt8>(0)
    private let headphones = Atomic<Bool>(false)
    private let state: UnsafeMutablePointer<State>
    private let delayLeft: UnsafeMutablePointer<Float>
    private let delayRight: UnsafeMutablePointer<Float>

    // Written by `prepare`, never while rendering.
    private var sampleRate: Float = 48000
    private var swayStep: Float = 0
    private var orbitStep: Float = 0
    private var swaySeconds: Float = 4
    private var orbitSeconds: Float = 12
    private var lowPole: Float = 0
    private var shadePole: Float = 0
    private var backPole: Float = 0
    private var longestDelay: Float = 0

    init(sampleRate: Double = 48000) {
        state = .allocate(capacity: 1)
        state.initialize(to: State())
        delayLeft = .allocate(capacity: Self.delayCapacity)
        delayLeft.initialize(repeating: 0, count: Self.delayCapacity)
        delayRight = .allocate(capacity: Self.delayCapacity)
        delayRight.initialize(repeating: 0, count: Self.delayCapacity)
        prepare(sampleRate: sampleRate)
    }

    deinit {
        state.deallocate()
        delayLeft.deallocate()
        delayRight.deallocate()
    }

    /// Not while rendering.
    func prepare(sampleRate: Double) {
        let rate = Float(sampleRate)
        self.sampleRate = rate
        func pole(_ cutoff: Float) -> Float { 1 - expf(-Self.pi2 * min(cutoff, rate * 0.45) / rate) }
        // One gentle slope, so the two halves add back up exactly. Set well
        // above the bass: at 120 Hz about 1 dB still moves.
        lowPole = pole(280)
        shadePole = pole(5000)
        backPole = pole(7000)
        longestDelay = min(0.0006 * rate, Float(Self.delayCapacity - 2 - Self.blockSize))
        updateSteps()
    }

    /// Gives a layer its own pace, direction and starting point, so moving
    /// layers never travel as a block. Not while rendering.
    func vary(by id: UUID) {
        let bytes = id.uuid
        func unit(_ byte: UInt8) -> Float { Float(byte) / 255 }
        swaySeconds = 4 * (0.85 + 0.3 * unit(bytes.8 ^ bytes.0))
        orbitSeconds = 12 * (0.85 + 0.3 * unit(bytes.9 ^ bytes.1))
        if bytes.10 & 1 == 1 { orbitSeconds = -orbitSeconds }
        state.pointee.swayPhase = Self.pi2 * unit(bytes.11)
        state.pointee.orbitPhase = Self.pi2 * unit(bytes.12)
        updateSteps()
    }

    private func updateSteps() {
        swayStep = Self.pi2 / (swaySeconds * sampleRate)
        orbitStep = Self.pi2 / (orbitSeconds * sampleRate)
    }

    // MARK: - Controls, from any thread

    var motion: LayerMotion {
        get {
            switch mode.load(ordering: .relaxed) {
            case 1: return .sway
            case 2: return .orbit
            default: return .still
            }
        }
        set {
            let value: UInt8 = switch newValue {
            case .still: 0
            case .sway: 1
            case .orbit: 2
            }
            mode.store(value, ordering: .relaxed)
        }
    }

    var usesHeadphoneCues: Bool {
        get { headphones.load(ordering: .relaxed) }
        set { headphones.store(newValue, ordering: .relaxed) }
    }

    // MARK: - Rendering

    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        let mode = mode.load(ordering: .relaxed)
        if mode == 0, !state.pointee.isAwake {
            state.pointee.hasRendered = true
            return
        }
        if !state.pointee.isAwake { wake() }

        let wantsHeadphones: Float = headphones.load(ordering: .relaxed) ? 1 : 0
        if !state.pointee.hasRendered {
            // Moving from the first sample on: start in position. The layer's
            // own fade-in covers it.
            state.pointee.hasRendered = true
            state.pointee.sway = mode == 1 ? 1 : 0
            state.pointee.orbit = mode == 2 ? 1 : 0
            state.pointee.headphones = wantsHeadphones
        }

        var done = 0
        while done < frameCount {
            let count = min(Self.blockSize, frameCount - done)
            render(left + done, right + done, count, mode: mode, headphones: wantsHeadphones)
            done += count
        }
        if mode == 0, state.pointee.sway == 0, state.pointee.orbit == 0 { state.pointee.isAwake = false }
    }

    private func wake() {
        state.pointee.isAwake = true
        state.pointee.left = Channel()
        state.pointee.right = Channel()
        state.pointee.cuesLeft = Cues()
        state.pointee.cuesRight = Cues()
        state.pointee.back = 0
        state.pointee.side = 1
        state.pointee.level = 1
        state.pointee.middlePower = 0
        state.pointee.sidePower = 0
        delayLeft.update(repeating: 0, count: Self.delayCapacity)
        delayRight.update(repeating: 0, count: Self.delayCapacity)
    }

    private func render(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int, mode: UInt8, headphones: Float) {
        var s = state.pointee
        let frames = Float(count)
        let glide = 1 - expf(-frames / (0.3 * sampleRate))
        s.sway = Self.settle(s.sway, toward: mode == 1 ? 1 : 0, glide)
        s.orbit = Self.settle(s.orbit, toward: mode == 2 ? 1 : 0, glide)
        s.headphones = Self.settle(s.headphones, toward: headphones, glide)
        s.swayPhase = Self.wrapped(s.swayPhase + swayStep * frames)
        s.orbitPhase = Self.wrapped(s.orbitPhase + orbitStep * frames)

        // Where the layer is: -1 left to 1 right, and how far behind.
        let reach = 0.6 + 0.4 * s.headphones
        let position = reach * (0.6 * s.sway * sinf(s.swayPhase) + 0.8 * s.orbit * sinf(s.orbitPhase))
        let behind = s.orbit * s.headphones * max(0, -cosf(s.orbitPhase))
        let far = min(1, abs(position) / 0.8) * s.headphones
        let angle = (position + 1) * Float.pi / 4

        // A place is narrower than a full stereo image, so the image is drawn
        // in while moving and the level it loses is made up.
        let moving = min(1, s.sway + s.orbit)
        let side = 1 - moving * (0.4 + 0.3 * s.headphones)
        let power = s.middlePower + s.sidePower
        let makeup = power > 1e-9 ? min(1.41, (power / (s.middlePower + s.sidePower * side * side)).squareRoot()) : 1
        // The head's shadow costs about half a decibel over a circle.
        let level = (makeup * (1 - 0.18 * behind) * (1 + 0.06 * s.orbit * s.headphones))

        let toLeft = Cues(gain: 1.41421356 * cosf(angle), delay: position > 0 ? far * longestDelay : 0, shade: position > 0 ? far : 0)
        let toRight = Cues(gain: 1.41421356 * sinf(angle), delay: position < 0 ? far * longestDelay : 0, shade: position < 0 ? far : 0)

        let scale = 1 / frames
        var cuesLeft = s.cuesLeft, cuesRight = s.cuesRight
        let gainLeftStep = (toLeft.gain - cuesLeft.gain) * scale, gainRightStep = (toRight.gain - cuesRight.gain) * scale
        let delayLeftStep = (toLeft.delay - cuesLeft.delay) * scale, delayRightStep = (toRight.delay - cuesRight.delay) * scale
        let shadeLeftStep = (toLeft.shade - cuesLeft.shade) * scale, shadeRightStep = (toRight.shade - cuesRight.shade) * scale
        var back = s.back, width = s.side, overall = s.level
        let backStep = (behind - back) * scale, widthStep = (side - width) * scale, overallStep = (level - overall) * scale

        var channelLeft = s.left, channelRight = s.right
        var write = s.writeIndex
        var middleSum: Float = 0, sideSum: Float = 0
        let mask = Self.delayCapacity - 1
        let lowPole = lowPole, shadePole = shadePole, backPole = backPole

        for i in 0..<count {
            cuesLeft.gain += gainLeftStep
            cuesRight.gain += gainRightStep
            cuesLeft.delay += delayLeftStep
            cuesRight.delay += delayRightStep
            cuesLeft.shade += shadeLeftStep
            cuesRight.shade += shadeRightStep
            back += backStep
            width += widthStep
            overall += overallStep

            // Keep the bottom where it was; only the rest travels.
            channelLeft.low += (left[i] - channelLeft.low) * lowPole
            channelRight.low += (right[i] - channelRight.low) * lowPole
            let highLeft = left[i] - channelLeft.low
            let highRight = right[i] - channelRight.low
            let middle = (highLeft + highRight) * 0.5
            let sides = (highLeft - highRight) * 0.5
            middleSum += middle * middle
            sideSum += sides * sides

            delayLeft[write] = middle + sides * width
            delayRight[write] = middle - sides * width
            var l = Self.read(delayLeft, write, cuesLeft.delay, mask)
            var r = Self.read(delayRight, write, cuesRight.delay, mask)
            write = (write + 1) & mask

            channelLeft.shade += (l - channelLeft.shade) * shadePole
            channelRight.shade += (r - channelRight.shade) * shadePole
            l += (channelLeft.shade - l) * cuesLeft.shade
            r += (channelRight.shade - r) * cuesRight.shade
            channelLeft.back += (l - channelLeft.back) * backPole
            channelRight.back += (r - channelRight.back) * backPole
            l += (channelLeft.back - l) * back
            r += (channelRight.back - r) * back

            left[i] = channelLeft.low + l * cuesLeft.gain * overall
            right[i] = channelRight.low + r * cuesRight.gain * overall
        }

        s.left = Self.flushed(channelLeft)
        s.right = Self.flushed(channelRight)
        s.cuesLeft = toLeft
        s.cuesRight = toRight
        s.back = behind
        s.side = side
        s.level = level
        s.writeIndex = write
        let settle = 1 - expf(-frames / (0.5 * sampleRate))
        s.middlePower += (middleSum * scale - s.middlePower) * settle
        s.sidePower += (sideSum * scale - s.sidePower) * settle
        if s.middlePower < 1e-20 { s.middlePower = 0 }
        if s.sidePower < 1e-20 { s.sidePower = 0 }
        state.pointee = s
    }

    /// `delay` samples back, between two samples if need be; exactly the
    /// newest sample at 0.
    @inline(__always)
    private static func read(_ buffer: UnsafeMutablePointer<Float>, _ write: Int, _ delay: Float, _ mask: Int) -> Float {
        let clamped = max(0, delay)
        let whole = Int(clamped)
        let part = clamped - Float(whole)
        let newer = buffer[(write - whole) & mask]
        return newer + (buffer[(write - whole - 1) & mask] - newer) * part
    }

    @inline(__always)
    private static func settle(_ value: Float, toward target: Float, _ amount: Float) -> Float {
        let next = value + (target - value) * amount
        return abs(next - target) < 1e-4 ? target : next
    }

    @inline(__always)
    private static func wrapped(_ phase: Float) -> Float {
        if phase >= pi2 { return phase - pi2 }
        return phase < 0 ? phase + pi2 : phase
    }

    @inline(__always)
    private static func flushed(_ channel: Channel) -> Channel {
        var channel = channel
        if abs(channel.low) < 1e-15 { channel.low = 0 }
        if abs(channel.shade) < 1e-15 { channel.shade = 0 }
        if abs(channel.back) < 1e-15 { channel.back = 0 }
        return channel
    }
}
