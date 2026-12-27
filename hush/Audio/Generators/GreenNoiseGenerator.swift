import Foundation

// Green noise: white noise gathered around 500 Hz, the middle of the
// spectrum, with a gentle fall to both sides.
nonisolated final class GreenNoiseGenerator: TextureGenerator, @unchecked Sendable {
    private struct State {
        var rng: AudioRNG
        var left: StateVariableFilter
        var right: StateVariableFilter
    }

    private let state: UnsafeMutablePointer<State>

    init(sampleRate: Double = 44100, seed: UInt32 = 0) {
        state = .allocate(capacity: 1)
        super.init(sampleRate: sampleRate, scratchBlocks: 1)
        let band = StateVariableFilter(cutoff: 500, q: 0.7, sampleRate: self.sampleRate)
        state.initialize(to: State(rng: .stream(seed: seed, 1), left: band, right: band))
    }

    deinit { state.deallocate() }

    override func renderBlock(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, character: Float) {
        let n = Self.blockSize
        let gain = 1.35 * whiteScale
        state.pointee.rng.fillWhite(left, n, gain: gain)
        state.pointee.rng.fillWhite(right, n, gain: gain)
        Self.blend(left, right, 0.35)
        state.pointee.left.bandpass(left, n)
        state.pointee.right.bandpass(right, n)
    }
}
