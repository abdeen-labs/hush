@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import hush

// Sway and Orbit: what the processor does to sound, what may move, and the
// whole engine rendering moving layers offline. Nothing here is played.

// MARK: - Helpers

private struct StereoClip {
    var left: [Float] = []
    var right: [Float] = []

    var power: Float {
        (left.reduce(0) { $0 + $1 * $1 } + right.reduce(0) { $0 + $1 * $1 }) / Float(max(1, 2 * left.count))
    }

    /// Right over left in decibels, per quarter second.
    func balance(sampleRate: Double = 48000) -> [Float] {
        let window = Int(sampleRate / 4)
        return stride(from: 0, to: left.count - window + 1, by: window).map { start in
            let l = left[start..<start + window].reduce(Float(1e-12)) { $0 + $1 * $1 }
            let r = right[start..<start + window].reduce(Float(1e-12)) { $0 + $1 * $1 }
            return 10 * log10f(r / l)
        }
    }

    /// The sharpest corner in the waveform against the average one near it.
    var worstCorner: Float {
        [left, right].map { x -> Float in
            let bend = (2..<x.count).map { abs(x[$0] - 2 * x[$0 - 1] + x[$0 - 2]) }
            return stride(from: 0, to: bend.count - 960, by: 480).map { start in
                let part = bend[start..<start + 960]
                let mean = (part.reduce(0) { $0 + $1 * $1 } / 960).squareRoot()
                return mean < 1e-6 ? 0 : part.max()! / mean
            }.max() ?? 0
        }.max()!
    }
}

private func noise(seconds: Double, seed: UInt32 = 4) -> StereoClip {
    let count = Int(seconds * 48000)
    let generator = GreenNoiseGenerator(sampleRate: 48000, seed: seed)
    var clip = StereoClip(left: .init(repeating: 0, count: count), right: .init(repeating: 0, count: count))
    clip.left.withUnsafeMutableBufferPointer { left in
        clip.right.withUnsafeMutableBufferPointer { right in
            generator.generateStereo(left: left.baseAddress!, right: right.baseAddress!, frameCount: count)
        }
    }
    return clip
}

private func sine(_ frequency: Double, seconds: Double) -> StereoClip {
    let wave = (0..<Int(seconds * 48000)).map { Float(0.4 * sin(2 * Double.pi * frequency * Double($0) / 48000)) }
    return StereoClip(left: wave, right: wave)
}

private func run(
    _ motion: LayerMotionProcessor, on clip: StereoClip, sizes: [Int] = [512], before: (Int) -> Void = { _ in }
) -> StereoClip {
    var clip = clip
    let total = clip.left.count
    clip.left.withUnsafeMutableBufferPointer { left in
        clip.right.withUnsafeMutableBufferPointer { right in
            var done = 0, call = 0
            while done < total {
                let count = min(sizes[call % sizes.count], total - done)
                before(done)
                motion.process(left: left.baseAddress! + done, right: right.baseAddress! + done, frameCount: count)
                done += count
                call += 1
            }
        }
    }
    return clip
}

private func mover(_ kind: LayerMotion, headphones: Bool, id: UUID? = nil) -> LayerMotionProcessor {
    let motion = LayerMotionProcessor(sampleRate: 48000)
    if let id { motion.vary(by: id) }
    motion.usesHeadphoneCues = headphones
    motion.motion = kind
    return motion
}

// MARK: - The processor

struct LayerMotionProcessorTests {

    @Test func stillLeavesEverySampleAlone() {
        let source = noise(seconds: 1)
        let out = run(mover(.still, headphones: true), on: source)
        #expect(out.left == source.left)
        #expect(out.right == source.right)
    }

    @Test(arguments: [LayerMotion.sway, .orbit], [true, false])
    func movesWithoutChangingTheLevel(kind: LayerMotion, headphones: Bool) {
        let source = noise(seconds: 24)
        let out = run(mover(kind, headphones: headphones), on: source)
        #expect(abs(10 * log10f(out.power / source.power)) < 1.5)
        let balance = out.balance()
        #expect(balance.max()! > 2.5)
        #expect(balance.min()! < -2.5)
        #expect(out.left.allSatisfy(\.isFinite) && out.right.allSatisfy(\.isFinite))
    }

    @Test func headphonesMoveFurtherThanSpeakers() {
        let source = noise(seconds: 14)
        let near = run(mover(.orbit, headphones: true), on: source).balance().map(abs).max()!
        let far = run(mover(.orbit, headphones: false), on: source).balance().map(abs).max()!
        #expect(near > far + 2)
    }

    @Test(arguments: [LayerMotion.sway, .orbit])
    func theBottomStaysInTheMiddle(kind: LayerMotion) {
        for frequency in [50.0, 80, 120] {
            let out = run(mover(kind, headphones: true), on: sine(frequency, seconds: 14))
            #expect(out.balance().map(abs).max()! < 1.5, "\(frequency) Hz")
        }
    }

    @Test func switchingNeverClicks() {
        // A plain tone hides nothing.
        for source in [sine(330, seconds: 8), noise(seconds: 8)] {
            let motion = mover(.still, headphones: true)
            let steps: [LayerMotion] = [.still, .orbit, .sway, .still, .orbit, .still, .sway]
            let out = run(motion, on: source, sizes: [512, 471, 1024, 33]) { frame in
                let step = Int(Double(frame) / 48000 / 0.37)
                motion.motion = steps[step % steps.count]
                motion.usesHeadphoneCues = (step / 3) % 2 == 0
            }
            #expect(out.worstCorner < source.worstCorner * 1.35)
        }
    }

    @Test func turningItOffEndsExactlyWhereItWas() {
        let source = noise(seconds: 8)
        let motion = mover(.orbit, headphones: true)
        let out = run(motion, on: source) { frame in
            if frame > 2 * 48000 { motion.motion = .still }
        }
        let tail = 6 * 48000
        #expect(Array(out.left[tail...]) == Array(source.left[tail...]))
        #expect(Array(out.right[tail...]) == Array(source.right[tail...]))
        #expect(out.left[..<48000] != source.left[..<48000])
    }

    @Test func layersDoNotMoveAsABlock() {
        let source = noise(seconds: 13)
        let ids = ["0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F0", "3B7C9A10-52E4-4C1D-9F60-7A8B12C4D6E8"].map { UUID(uuidString: $0)! }
        let paths = ids.map { run(mover(.orbit, headphones: false, id: $0), on: source).balance() }
        let gap = zip(paths[0], paths[1]).map { abs($0 - $1) }.max()!
        #expect(gap > 3)
        #expect(paths[0] == run(mover(.orbit, headphones: false, id: ids[0]), on: source).balance())
    }

    @Test(arguments: [44100.0, 48000, 96000])
    func anyRateAndAnyFrameCount(sampleRate: Double) {
        let motion = LayerMotionProcessor(sampleRate: sampleRate)
        motion.usesHeadphoneCues = true
        motion.motion = .orbit
        let source = noise(seconds: 3)
        let out = run(motion, on: source, sizes: [1, 4096, 7, 512, 31, 33])
        #expect(out.left.allSatisfy(\.isFinite) && out.right.allSatisfy(\.isFinite))
        #expect(abs(10 * log10f(out.power / source.power)) < 3)
    }
}

// MARK: - Tone loudness

struct ToneLoudnessTests {

    @Test func highPitchesEaseOffSmoothly() {
        for frequency: Float in [100, 174, 396, 432, 528] {
            #expect(ToneLoudness.gain(at: frequency) == 1)
        }
        var previous = ToneLoudness.gain(at: 528)
        for frequency in stride(from: Float(530), through: 4000, by: 2) {
            let gain = ToneLoudness.gain(at: frequency)
            #expect(gain <= previous)
            #expect(previous - gain < 0.01)
            previous = gain
        }
        #expect(ToneLoudness.gain(at: 600) > 0.93)
        #expect((0.4...0.75).contains(ToneLoudness.gain(at: 963)))
    }
}

// MARK: - Models

@MainActor
struct LayerMotionModelTests {

    @Test func everythingButBinauralBeatsCanMove() {
        #expect(SoundType.allCases.filter { !$0.supportsMotion } == [.binauralBeats])
    }

    @Test func groupsCoverEveryGeneratedSoundOnce() {
        let grouped = SoundType.brainSounds + SoundType.liveSounds
        #expect(Set(grouped).count == grouped.count)
        #expect(Set(grouped) == Set(SoundType.allCases.filter(\.isGenerated)))
        #expect(SoundType.allCases.filter(\.isBrainSound).count == SoundType.brainSounds.count)
    }

    @Test func motionSurvivesSavingAndOldFilesStayStill() throws {
        let moving = SoundSource(type: .surf, volume: 0.5, motion: .orbit)
        let copy = try JSONDecoder().decode(SoundSource.self, from: JSONEncoder().encode(moving))
        #expect(copy.motion == .orbit)

        let old = Data(#"{"id":"0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F0","type":"Brown Noise","volume":0.4}"#.utf8)
        #expect(try JSONDecoder().decode(SoundSource.self, from: old).effectiveMotion == .still)

        let odd = Data(#"{"id":"0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F0","type":"Binaural Beats","volume":0.4,"motion":"orbit"}"#.utf8)
        #expect(try JSONDecoder().decode(SoundSource.self, from: odd).effectiveMotion == .still)
    }

    @Test func motionIsPartOfTheLayer() {
        let still = SoundSource(type: .fan, volume: 0.5)
        #expect(!still.isSameLayer(as: SoundSource(type: .fan, volume: 0.5, motion: .sway)))
        #expect(still.isSameLayer(as: SoundSource(type: .fan, volume: 0.5, motion: .still)))
        #expect(SoundSource(type: .binauralBeats, motion: .orbit).isSameLayer(as: SoundSource(type: .binauralBeats)))
    }

    @Test func viewModelStoresMotionAndSkipsBinaural() {
        let vm = PlayerViewModel()
        vm.addSource(.fan)
        vm.addSource(.binauralBeats)
        for source in vm.activeSources { vm.updateMotion(for: source, value: .sway) }
        #expect(vm.activeSources.map(\.motion) == [.sway, nil])
        vm.updateMotion(for: vm.activeSources[0], value: .still)
        #expect(vm.activeSources[0].motion == nil)
    }
}

// MARK: - The whole engine, offline

/// An engine of its own whose output is rendered to memory: no device opens.
@MainActor
private final class OfflineRig {
    let engine = AudioEngine()
    private var graph: AVAudioEngine?
    private(set) var starts = 0

    init() {
        engine.startEngineIO = { [unowned self] graph in
            let hardware = graph.outputNode.inputFormat(forBus: 0)
            let rate = hardware.sampleRate > 0 ? hardware.sampleRate : AudioConstants.sampleRate
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
            try graph.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
            // Muted builds end in a silent mixer; open it, as this goes nowhere.
            if let mute = graph.inputConnectionPoint(for: graph.outputNode, inputBus: 0)?.node as? AVAudioMixerNode {
                mute.outputVolume = 1
            }
            try graph.start()
            self.graph = graph
            self.starts += 1
        }
    }

    var sampleRate: Double { graph?.manualRenderingFormat.sampleRate ?? 0 }

    func render(seconds: Double) throws -> StereoClip {
        let graph = try #require(graph)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: graph.manualRenderingFormat, frameCapacity: 512))
        var clip = StereoClip()
        while Double(clip.left.count) < seconds * sampleRate {
            guard try graph.renderOffline(512, to: buffer) == .success else { break }
            let channels = try #require(buffer.floatChannelData)
            clip.left += UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength))
            clip.right += UnsafeBufferPointer(start: channels[1], count: Int(buffer.frameLength))
        }
        return clip
    }

    /// Keeps rendering until the layer can be heard and its fade is over.
    func settle() async throws {
        var quiet = true
        for _ in 0..<200 where quiet {
            try await Task.sleep(for: .milliseconds(50))
            quiet = try render(seconds: 0.1).power < 1e-7
        }
        try #require(!quiet)
        try await Task.sleep(for: .seconds(1.2))
    }

    /// Makes the graph rebuild itself, as after a device or rate change.
    func rebuild() {
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: graph)
    }
}

@MainActor
@Suite(.serialized)
struct LayerMotionEngineTests {

    /// Uneven recordings lean a little on their own, so motion is judged
    /// against the same layer standing still.
    private func swing(_ clip: StereoClip, _ rate: Double) -> Float {
        let balance = clip.balance(sampleRate: rate)
        return (balance.max() ?? 0) - (balance.min() ?? 0)
    }

    @Test(arguments: [nil, "moodist.rain.light"] as [String?])
    func aLayerMovesStopsAndSurvivesARebuild(assetID: String?) async throws {
        let rig = OfflineRig()
        let engine = rig.engine
        let id = try #require(UUID(uuidString: "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F0"))
        defer { engine.syncSources([]) }

        engine.addSource(id: id, type: assetID == nil ? .greenNoise : .sampleAsset, volume: 0.6, assetID: assetID)
        engine.start()
        try await rig.settle()
        let node = try #require(engine.attachedNode(for: id))
        let still = try rig.render(seconds: 14)

        engine.updateMotion(for: id, value: .orbit)
        let moving = try rig.render(seconds: 16)
        #expect(swing(moving, rig.sampleRate) > swing(still, rig.sampleRate) + 4)
        #expect(abs(10 * log10f(moving.power / still.power)) < 1.5)
        #expect(moving.worstCorner < still.worstCorner * 1.5)
        #expect(engine.attachedNode(for: id) === node, "Motion must not restart the sound")

        // The layer's fader still works with the unit in the chain.
        engine.setVolume(0.3, for: id)
        try await Task.sleep(for: .milliseconds(200))
        _ = try rig.render(seconds: 1)
        let quieter = try rig.render(seconds: 14)
        #expect(abs(10 * log10f(moving.power / quieter.power) - 6) < 1.5)

        // A rebuild brings the layer back still in motion.
        rig.rebuild()
        for _ in 0..<100 where rig.starts < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(rig.starts == 2)
        #expect(engine.appliedMotion(for: id) == .orbit)
        try await rig.settle()
        #expect(swing(try rig.render(seconds: 14), rig.sampleRate) > swing(still, rig.sampleRate) + 3)

        engine.updateMotion(for: id, value: .still)
        _ = try rig.render(seconds: 4)
        #expect(swing(try rig.render(seconds: 6), rig.sampleRate) < swing(still, rig.sampleRate) + 1)

        // Stopping fades, pauses and comes back.
        engine.stop()
        for _ in 0..<100 where engine.isPlaying { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!engine.isPlaying)
    }

    /// Synchronous throughout, so the engine's own drift timer never ticks
    /// between the steps taken here.
    @Test func driftSwitchedOffWhilePausedStillLetsGo() throws {
        let rig = OfflineRig()
        let engine = rig.engine
        let id = UUID()
        defer { engine.syncSources([]) }
        engine.addSource(id: id, type: .greenNoise, volume: 0.6)
        engine.start()
        engine.setDriftEnabled(true)
        engine.driftStep(elapsed: 40, from: [:])
        let wandered = LevelDrift.gain(at: 40, seed: id)
        #expect(abs(try #require(engine.appliedGain(for: id)) - 0.6 * wandered) < 0.001)

        engine.stop()
        engine.setDriftEnabled(false)
        engine.start()
        #expect(engine.driftStep(elapsed: 2, from: [id: wandered]) == false)
        #expect(engine.driftStep(elapsed: 4, from: [id: wandered]))
        #expect(abs(try #require(engine.appliedGain(for: id)) - 0.6) < 0.001)
    }

    @Test func syncChangesMotionInPlaceAndIgnoresBinaural() throws {
        let engine = AudioEngine()
        defer { engine.syncSources([]) }
        var fan = SoundSource(type: .fan, volume: 0.5)
        let beats = SoundSource(type: .binauralBeats, volume: 0.3, motion: .orbit)
        var fire = SoundSource(type: .sampleAsset, volume: 0.5, assetID: "sample.fire.crackling", motion: .sway)
        engine.syncSources([fan, beats, fire])
        #expect(engine.appliedMotion(for: fan.id) == .still)
        #expect(engine.appliedMotion(for: beats.id) == nil)
        #expect(engine.appliedMotion(for: fire.id) == .sway)

        let nodes = try [fan, fire].map { try #require(engine.attachedNode(for: $0.id)) }
        fan.motion = .orbit
        fire.motion = nil
        engine.syncSources([fan, beats, fire])
        engine.updateMotion(for: beats.id, value: .sway)
        #expect(engine.appliedMotion(for: fan.id) == .orbit)
        #expect(engine.appliedMotion(for: beats.id) == nil)
        #expect(engine.appliedMotion(for: fire.id) == .still)
        #expect(engine.attachedNode(for: fan.id) === nodes[0])
        #expect(engine.attachedNode(for: fire.id) === nodes[1])
    }
}
