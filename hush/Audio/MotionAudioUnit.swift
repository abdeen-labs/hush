@preconcurrency import AVFoundation

/// Runs a `LayerMotionProcessor` on a recorded layer: player → this → mixer.
///
/// A generated layer applies motion inside its own render callback, but
/// `AVAudioPlayerNode` renders out of reach, so its sound passes through this
/// effect. It lives in the app's process and is never offered to other apps.
/// It stays in the chain for the layer's whole life, because wiring a node
/// into a playing graph clicks; when the layer is still it hands the player's
/// buffers on untouched.
nonisolated final class MotionAudioUnit: AUAudioUnit, @unchecked Sendable {
    static let componentDescription = AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: 0x6D6F_746E, // 'motn'
        componentManufacturer: 0x4875_7368, // 'Hush'
        // Without this a sandboxed app (the Mac one) may not open it. It
        // touches nothing but the samples it is handed.
        componentFlags: AudioComponentFlags.sandboxSafe.rawValue,
        componentFlagsMask: 0
    )

    /// Registers the unit, once, and makes sure it opens: `AVAudioUnitEffect`
    /// raises an uncatchable exception where this only throws.
    private static let isAvailable: Bool = {
        AUAudioUnit.registerSubclass(
            MotionAudioUnit.self, as: componentDescription, name: "Hush: Layer Motion", version: 1
        )
        return (try? AUAudioUnit(componentDescription: componentDescription)) is MotionAudioUnit
    }()

    /// A node ready to attach, with the processor that steers it.
    static func makeNode() -> (node: AVAudioUnitEffect, motion: LayerMotionProcessor)? {
        guard isAvailable else { return nil }
        let node = AVAudioUnitEffect(audioComponentDescription: componentDescription)
        guard let unit = node.auAudioUnit as? MotionAudioUnit else { return nil }
        return (node, unit.motion)
    }

    let motion = LayerMotionProcessor()

    private let inputBus: AUAudioUnitBus
    private let outputBus: AUAudioUnitBus
    // Set right after super.init: each needs the unit itself.
    private var inputs: AUAudioUnitBusArray!
    private var outputs: AUAudioUnitBusArray!
    /// Used only when the host brings no output memory of its own.
    private let spare = SpareBuffers()

    override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        inputBus = try AUAudioUnitBus(format: format)
        outputBus = try AUAudioUnitBus(format: format)
        try super.init(componentDescription: componentDescription, options: options)
        inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inputBus])
        outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])
        maximumFramesToRender = 4096
    }

    override var inputBusses: AUAudioUnitBusArray { inputs }
    override var outputBusses: AUAudioUnitBusArray { outputs }
    override var channelCapabilities: [NSNumber]? { [2, 2] }
    override var canProcessInPlace: Bool { true }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        guard inputBus.format == outputBus.format, outputBus.format.channelCount == 2 else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        motion.prepare(sampleRate: outputBus.format.sampleRate)
        spare.allocate(frames: Int(maximumFramesToRender))
    }

    override var internalRenderBlock: AUInternalRenderBlock {
        // The unit outlives its render block's use, so neither is retained
        // per cycle. The buffers are reached by plain pointer for the same
        // reason: nothing here calls out of this file but the player.
        let motion = Unmanaged.passUnretained(motion)
        let spare = Unmanaged.passUnretained(spare)
        let firstBuffer = MemoryLayout<AudioBufferList>.offset(of: \.mBuffers) ?? 8

        return { flags, timestamp, frameCount, _, output, _, pullInput in
            guard let pullInput else { return kAudioUnitErr_NoConnection }
            let isStereo = output.pointee.mNumberBuffers >= 2
            let buffers = UnsafeMutableRawPointer(output).advanced(by: firstBuffer).assumingMemoryBound(to: AudioBuffer.self)
            // The player must write into memory that is ours to change: left
            // to provide its own, it could hand over the loop buffer itself.
            if isStereo, buffers[0].mData == nil || buffers[1].mData == nil {
                spare._withUnsafeGuaranteedRef { $0.fill(buffers, frames: frameCount) }
            }
            let status = pullInput(flags, timestamp, frameCount, 0, output)
            guard status == noErr, isStereo,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return status }
            motion._withUnsafeGuaranteedRef { $0.process(left: left, right: right, frameCount: Int(frameCount)) }
            return noErr
        }
    }

    /// Two channels of plain memory, sized off the render thread.
    private final class SpareBuffers: @unchecked Sendable {
        private var left: UnsafeMutablePointer<Float>?
        private var right: UnsafeMutablePointer<Float>?
        private var frames = 0

        func allocate(frames: Int) {
            guard frames > self.frames else { return }
            release()
            left = .allocate(capacity: frames)
            left?.initialize(repeating: 0, count: frames)
            right = .allocate(capacity: frames)
            right?.initialize(repeating: 0, count: frames)
            self.frames = frames
        }

        func fill(_ buffers: UnsafeMutablePointer<AudioBuffer>, frames count: AUAudioFrameCount) {
            guard Int(count) <= frames, let left, let right else { return }
            let bytes = count * UInt32(MemoryLayout<Float>.size)
            buffers[0].mData = UnsafeMutableRawPointer(left)
            buffers[0].mDataByteSize = bytes
            buffers[1].mData = UnsafeMutableRawPointer(right)
            buffers[1].mDataByteSize = bytes
        }

        private func release() {
            left?.deallocate()
            right?.deallocate()
            left = nil
            right = nil
            frames = 0
        }

        deinit { release() }
    }
}
