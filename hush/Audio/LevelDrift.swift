import Foundation

/// The slow wander Drift puts on each layer's level, so a mix breathes like
/// a place instead of holding dead still.
///
/// Three sines per layer, with periods between 20 and 100 seconds and phases
/// seeded from the layer's id: layers never swell together, and the pattern
/// doesn't repeat within a session. Pure, so tests can check its bounds.
enum LevelDrift {
    /// Farthest a level strays from where the user set it, as a fraction.
    nonisolated static let depth: Double = 0.3

    nonisolated static func gain(at time: TimeInterval, seed: UUID) -> Float {
        let bytes = seed.uuid
        func unit(_ byte: UInt8) -> Double { Double(byte) / 255 }

        let slow = sin(time * 2 * .pi / (70 + 30 * unit(bytes.0)) + unit(bytes.1) * 2 * .pi)
        let middle = sin(time * 2 * .pi / (38 + 14 * unit(bytes.2)) + unit(bytes.3) * 2 * .pi)
        let quick = sin(time * 2 * .pi / (20 + 8 * unit(bytes.4)) + unit(bytes.5) * 2 * .pi)
        let wander = 0.55 * slow + 0.3 * middle + 0.15 * quick

        // Centered below 1: drift only ever takes level away from a loud
        // peak, so turning it on can't push a mix into the limiter.
        return Float(1 - depth / 2 + depth / 2 * wander)
    }
}
