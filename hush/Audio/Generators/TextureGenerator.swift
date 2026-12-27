import Foundation
import Synchronization

// Base for the synthesized textures (rain, surf, gusts, fan, cabin, bowls,
// chimes, green noise).
//
// Subclasses render fixed blocks of `blockSize` samples and update their slow
// controls once per block. This class cuts the blocks to whatever frame count
// the system asks for, so a texture sounds the same (and, seeded, is
// bit-identical) for any buffer size. It also owns the volume ramp, the glide
// on `character`, and a safety clip that leaves normal levels untouched.
//
// All render state sits behind pointers allocated in init and freed in
// deinit: no allocation, locks or reference counting while rendering.
nonisolated class TextureGenerator: SoundGenerator, @unchecked Sendable {
    private struct Output {
        var ramp = VolumeRamp()
        var character: Float = -1
        var position = TextureGenerator.blockSize
    }

    static var blockSize: Int { @inline(__always) get { 32 } }

    let sampleRate: Float
    let blocksPerSecond: Float
    /// Scales white noise so its level inside a given band is the same at
    /// every sample rate.
    let whiteScale: Float
    /// Working blocks for subclasses: block `n` starts at `scratch + n * blockSize`.
    let scratch: UnsafeMutablePointer<Float>

    private let _volume = Atomic<UInt32>(0x3F80_0000)
    private let _character = Atomic<UInt32>(0x3F00_0000)
    private let output: UnsafeMutablePointer<Output>
    private let blockLeft: UnsafeMutablePointer<Float>
    private let blockRight: UnsafeMutablePointer<Float>
    private let glide: Float

    var volume: Float {
        get { Float(bitPattern: _volume.load(ordering: .relaxed)) }
        set { _volume.store(newValue.bitPattern, ordering: .relaxed) }
    }

    /// The texture's one user control, 0...1 (`SoundType.characterControl`).
    var character: Float {
        get { Float(bitPattern: _character.load(ordering: .relaxed)) }
        set { _character.store((newValue.isFinite ? max(0, min(1, newValue)) : 0.5).bitPattern, ordering: .relaxed) }
    }

    /// `glide` is the seconds `character` takes to settle after a change.
    init(sampleRate: Double, scratchBlocks: Int, glide: Float = 0.25) {
        let size = Self.blockSize
        self.sampleRate = Float(sampleRate)
        blocksPerSecond = Float(sampleRate) / Float(size)
        whiteScale = (Float(sampleRate) / 48000).squareRoot()
        self.glide = 1 - expf(-3 * Float(size) / (glide * Float(sampleRate)))
        output = .allocate(capacity: 1)
        output.initialize(to: Output())
        blockLeft = .allocate(capacity: size)
        blockLeft.initialize(repeating: 0, count: size)
        blockRight = .allocate(capacity: size)
        blockRight.initialize(repeating: 0, count: size)
        scratch = .allocate(capacity: size * max(scratchBlocks, 1))
        scratch.initialize(repeating: 0, count: size * max(scratchBlocks, 1))
    }

    deinit {
        output.deallocate()
        blockLeft.deallocate()
        blockRight.deallocate()
        scratch.deallocate()
    }

    /// Overwrites one block of both channels at full volume.
    func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        left.update(repeating: 0, count: Self.blockSize)
        right.update(repeating: 0, count: Self.blockSize)
    }

    final func generateStereo(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var (gain, step) = output.pointee.ramp.step(toward: volume, frameCount: frameCount)
        var done = 0
        while done < frameCount {
            let (start, count) = nextRun(limit: frameCount - done)
            for i in 0..<count {
                left[done + i] = Self.limited(blockLeft[start + i]) * gain
                right[done + i] = Self.limited(blockRight[start + i]) * gain
                gain += step
            }
            done += count
        }
    }

    final func generateMono(into buffer: UnsafeMutablePointer<Float>, frameCount: Int) {
        var (gain, step) = output.pointee.ramp.step(toward: volume, frameCount: frameCount)
        var done = 0
        while done < frameCount {
            let (start, count) = nextRun(limit: frameCount - done)
            for i in 0..<count {
                buffer[done + i] = Self.limited(0.5 * (blockLeft[start + i] + blockRight[start + i])) * gain
                gain += step
            }
            done += count
        }
    }

    /// The next stretch of rendered samples, at most `limit` long.
    private func nextRun(limit: Int) -> (start: Int, count: Int) {
        if output.pointee.position == Self.blockSize {
            renderNextBlock()
            output.pointee.position = 0
        }
        let start = output.pointee.position
        let count = min(limit, Self.blockSize - start)
        output.pointee.position = start + count
        return (start, count)
    }

    private func renderNextBlock() {
        let target = character
        var value = output.pointee.character
        // The first block starts at the target; later changes glide.
        value = value < 0 ? target : value + (target - value) * glide
        output.pointee.character = value
        renderBlock(left: blockLeft, right: blockRight, character: value)
    }

    /// Straight through up to 0.8, then bends so nothing passes 0.94.
    @inline(__always)
    private static func limited(_ x: Float) -> Float {
        let size = abs(x)
        guard size > 0.8 else { return x }
        let bent = 0.8 + 0.14 * tanhf((size - 0.8) / 0.14)
        return x < 0 ? -bent : bent
    }

    // MARK: - Helpers for subclasses

    /// Reads a curve given by its values at character 0, 0.5 and 1.
    @inline(__always)
    static func curve(_ low: Float, _ middle: Float, _ high: Float, _ character: Float) -> Float {
        character < 0.5
            ? low + (middle - low) * character * 2
            : middle + (high - middle) * (character - 0.5) * 2
    }

    /// Copies the independent noise blocks `a` and `b` into each other so the
    /// channels share some of the sound: 0 leaves them apart, 1 makes them equal.
    @inline(__always)
    static func blend(_ a: UnsafeMutablePointer<Float>, _ b: UnsafeMutablePointer<Float>, _ amount: Float) {
        let scale = 1 / (1 + amount * amount).squareRoot()
        for i in 0..<blockSize {
            let x = a[i], y = b[i]
            a[i] = (x + y * amount) * scale
            b[i] = (y + x * amount) * scale
        }
    }
}
