import Foundation
import Testing
@testable import hush

// The synthesized textures (rain, surf, gusts, fan, cabin, bowls, chimes,
// green noise, glass pad, deep hum): the shape of their output at render time, and how their one
// parameter travels through models, view model and engine. All seeded, so a
// failure repeats.

private enum Texture: String, CaseIterable, CustomTestStringConvertible {
    case rainfall, surf, gusts, fan, airplaneCabin, singingBowls, windChimes, greenNoise
    case glassPad, deepHum

    var testDescription: String { rawValue }

    func make(sampleRate: Double = 48000, seed: UInt32 = 7, character: Float = 0.5) -> TextureGenerator {
        let generator: TextureGenerator = switch self {
        case .rainfall: RainfallGenerator(sampleRate: sampleRate, seed: seed)
        case .surf: SurfGenerator(sampleRate: sampleRate, seed: seed)
        case .gusts: GustsGenerator(sampleRate: sampleRate, seed: seed)
        case .fan: FanGenerator(sampleRate: sampleRate, seed: seed)
        case .airplaneCabin: AirplaneCabinGenerator(sampleRate: sampleRate, seed: seed)
        case .singingBowls: SingingBowlsGenerator(sampleRate: sampleRate, seed: seed)
        case .windChimes: WindChimesGenerator(sampleRate: sampleRate, seed: seed)
        case .greenNoise: GreenNoiseGenerator(sampleRate: sampleRate, seed: seed)
        case .glassPad: GlassPadGenerator(sampleRate: sampleRate, seed: seed)
        case .deepHum: DeepHumGenerator(sampleRate: sampleRate, seed: seed)
        }
        generator.character = character
        return generator
    }

    /// Struck metal: silence between events is right.
    var isSparse: Bool { self == .singingBowls || self == .windChimes }
}

private struct Rendered {
    var left: [Float] = []
    var right: [Float] = []

    var peak: Float { (left + right).reduce(0) { max($0, abs($1)) } }
    var isFinite: Bool { left.allSatisfy(\.isFinite) && right.allSatisfy(\.isFinite) }

    func rms(_ range: Range<Int>? = nil) -> Float {
        let range = range ?? left.indices
        let sum = range.reduce(Float(0)) { $0 + left[$1] * left[$1] + right[$1] * right[$1] }
        return (sum / Float(2 * range.count)).squareRoot()
    }

    var correlation: Float {
        var lr: Float = 0, ll: Float = 0, rr: Float = 0
        for i in left.indices {
            lr += left[i] * right[i]
            ll += left[i] * left[i]
            rr += right[i] * right[i]
        }
        return lr / (ll * rr).squareRoot()
    }

    /// The sharpest corner in the waveform against the average one around
    /// it. Noise stays near 5; a step from a bad parameter change is far more.
    var worstCorner: Float {
        func corners(_ x: [Float]) -> Float {
            let bend = (2..<x.count).map { abs(x[$0] - 2 * x[$0 - 1] + x[$0 - 2]) }
            let window = 960
            return stride(from: 0, to: bend.count - window, by: window / 2).map { start in
                let part = bend[start..<start + window]
                let mean = (part.reduce(0) { $0 + $1 * $1 } / Float(window)).squareRoot()
                return mean < 1e-5 ? 0 : part.max()! / mean
            }.max() ?? 0
        }
        return max(corners(left), corners(right))
    }
}

/// Renders `frames`, cycling through `sizes` as the callback's frame counts.
private func render(
    _ generator: any SoundGenerator, frames: Int, sizes: [Int] = [512],
    before: (Int) -> Void = { _ in }
) -> Rendered {
    let capacity = sizes.max()!
    let left = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
    let right = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
    defer {
        left.deallocate()
        right.deallocate()
    }
    var result = Rendered()
    var call = 0
    while result.left.count < frames {
        let count = min(sizes[call % sizes.count], frames - result.left.count)
        before(call)
        generator.generateStereo(left: left, right: right, frameCount: count)
        result.left += UnsafeBufferPointer(start: left, count: count)
        result.right += UnsafeBufferPointer(start: right, count: count)
        call += 1
    }
    return result
}

// MARK: - Output

struct SynthTextureOutputTests {

    @Test(arguments: Texture.allCases, [Float(0), 0.5, 1])
    fileprivate func staysInBoundsAndIsAudible(texture: Texture, character: Float) {
        let out = render(texture.make(character: character), frames: 5 * 48000)
        #expect(out.isFinite)
        #expect(out.peak < 0.95)
        #expect(out.rms() > (texture.isSparse ? 0.005 : 0.05))
        for channel in [out.left, out.right] {
            #expect(abs(channel.reduce(0, +) / Float(channel.count)) < 0.001)
        }
    }

    @Test(arguments: Texture.allCases, [44100.0, 48000, 96000])
    fileprivate func soundsTheSameAtEverySampleRate(texture: Texture, sampleRate: Double) {
        let reference = render(texture.make(), frames: 4 * 48000)
        let out = render(texture.make(sampleRate: sampleRate), frames: Int(4 * sampleRate))
        #expect(out.isFinite)
        #expect(out.peak < 0.95)
        let difference = 20 * log10(out.rms() / reference.rms())
        #expect(abs(difference) < 2, "\(difference) dB from the level at 48 kHz")
    }

    /// Blocks are cut to size, so the buffer size can't change the sound.
    @Test(arguments: Texture.allCases)
    fileprivate func anyFrameCountGivesTheSameSamples(texture: Texture) {
        let frames = 20000
        let steady = render(texture.make(), frames: frames)
        let odd = render(texture.make(), frames: frames, sizes: [1, 31, 32, 33, 7, 4096, 441, 2, 1023])
        #expect(steady.left == odd.left)
        #expect(steady.right == odd.right)
    }

    @Test(arguments: Texture.allCases)
    fileprivate func seedDecidesTheSound(texture: Texture) {
        let frames = 4 * 48000
        #expect(render(texture.make(seed: 3), frames: frames).left == render(texture.make(seed: 3), frames: frames).left)
        #expect(render(texture.make(seed: 3), frames: frames).left != render(texture.make(seed: 4), frames: frames).left)
    }

    @Test(arguments: Texture.allCases)
    fileprivate func isSilentAtVolumeZero(texture: Texture) {
        let generator = texture.make()
        generator.volume = 0
        #expect(render(generator, frames: 48000).peak == 0)
    }

    @Test(arguments: Texture.allCases)
    fileprivate func volumeRampsWithoutAJump(texture: Texture) {
        let generator = texture.make()
        let out = render(generator, frames: 48000) { call in
            generator.volume = call < 47 ? 1 : 0
        }
        // 512-frame calls: the 48th fades, everything after is silent.
        #expect(out.left[(48 * 512)...].allSatisfy { $0 == 0 })
        #expect(abs(out.left[48 * 512 - 1]) < 0.01)
    }

    @Test(arguments: Texture.allCases)
    fileprivate func channelsDifferButBelongTogether(texture: Texture) {
        // Busy, so several differently placed bowls and tubes are heard.
        let out = render(texture.make(character: 1), frames: 10 * 48000)
        #expect(out.left != out.right)
        #expect((0.2...0.97).contains(out.correlation), "correlation \(out.correlation)")
    }

    @Test(arguments: Texture.allCases)
    fileprivate func monoIsTheAverageOfBothChannels(texture: Texture) {
        let stereo = render(texture.make(), frames: 4096)
        let generator = texture.make()
        var mono = [Float](repeating: 0, count: 4096)
        mono.withUnsafeMutableBufferPointer { generator.generateMono(into: $0.baseAddress!, frameCount: 4096) }
        for i in mono.indices {
            #expect(abs(mono[i] - (stereo.left[i] + stereo.right[i]) / 2) < 1e-5)
        }
    }

    /// Slamming the slider between its ends must not add corners that a
    /// steady setting doesn't have.
    @Test(arguments: Texture.allCases)
    fileprivate func characterGlidesWithoutClicks(texture: Texture) {
        let frames = 6 * 48000
        let steady = max(
            render(texture.make(character: 0), frames: frames).worstCorner,
            render(texture.make(character: 1), frames: frames).worstCorner
        )
        let generator = texture.make(character: 0)
        let moving = render(generator, frames: frames) { call in
            generator.character = (call / 20) % 2 == 0 ? 0 : 1
        }
        #expect(moving.isFinite)
        #expect(moving.peak < 0.95)
        #expect(moving.worstCorner < steady * 1.35 + 0.5, "\(moving.worstCorner) against \(steady)")
    }

    /// Everything a person expects to hear soon after tapping a sound.
    @Test(arguments: Texture.allCases)
    fileprivate func startsWithinASecond(texture: Texture) {
        #expect(render(texture.make(), frames: 48000).peak > 0.02)
    }
}

struct TextureGeneratorTests {

    @Test func characterIsClampedAndNeverNaN() {
        let generator = FanGenerator(sampleRate: 48000, seed: 1)
        #expect(generator.character == 0.5)
        generator.character = 3
        #expect(generator.character == 1)
        generator.character = -2
        #expect(generator.character == 0)
        generator.character = .nan
        #expect(generator.character == 0.5)
    }

    @Test func aDownpourIsLouderThanADrizzle() {
        func level(_ character: Float) -> Float {
            render(Texture.rainfall.make(character: character), frames: 4 * 48000).rms()
        }
        #expect(level(1) > level(0) * 1.2)
    }
}

struct StateVariableFilterTests {
    private func level(of frequency: Float, _ body: (inout StateVariableFilter, UnsafeMutablePointer<Float>, Int) -> Void) -> Float {
        var filter = StateVariableFilter(cutoff: 1000, q: 0.707, sampleRate: 48000)
        var samples = (0..<9600).map { sinf(2 * .pi * frequency * Float($0) / 48000) }
        samples.withUnsafeMutableBufferPointer { body(&filter, $0.baseAddress!, $0.count) }
        return samples[4800...].reduce(0) { max($0, abs($1)) }
    }

    @Test func eachOutputPassesItsOwnBand() {
        #expect(level(of: 100) { $0.lowpass($1, $2) } > 0.95)
        #expect(level(of: 10000) { $0.lowpass($1, $2) } < 0.02)
        #expect(level(of: 100) { $0.highpass($1, $2) } < 0.02)
        #expect(level(of: 10000) { $0.highpass($1, $2) } > 0.95)
        #expect(abs(level(of: 1000) { $0.bandpass($1, $2) } - 1) < 0.02)
        #expect(level(of: 100) { $0.bandpass($1, $2) } < 0.2)
    }

    @Test func survivesAnImpossibleCutoff() {
        var filter = StateVariableFilter(cutoff: 90000, q: 0.7, sampleRate: 44100)
        var samples = [Float](repeating: 1, count: 4096)
        samples.withUnsafeMutableBufferPointer { filter.lowpass($0.baseAddress!, $0.count) }
        #expect(samples.allSatisfy { $0.isFinite && abs($0) < 2 })
    }
}

struct ResonantBankTests {
    @Test func repeatedStrikesNeverPassTheCeiling() {
        let bank = ResonantBank(capacity: 1, sampleRate: 48000, blockSize: 32)
        defer { bank.deallocate() }
        bank.tune(0, frequency: 440, t60: 10, attack: 0.005, ceiling: 0.5, left: 1, right: 0)
        var left = [Float](repeating: 0, count: 32), right = left
        var peak: Float = 0
        for block in 0..<3000 {
            if block % 50 == 0 { bank.strike(0, level: 0.3) }
            left = [Float](repeating: 0, count: 32)
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    bank.render(left: l.baseAddress!, right: r.baseAddress!)
                }
            }
            peak = max(peak, left.reduce(0) { max($0, abs($1)) })
        }
        #expect(peak > 0.45 && peak <= 0.505)
        #expect(right.allSatisfy { $0 == 0 })
    }

    @Test func partialsAboveTheSampleRateStaySilent() {
        let bank = ResonantBank(capacity: 1, sampleRate: 44100, blockSize: 32)
        defer { bank.deallocate() }
        bank.tune(0, frequency: 21000, t60: 1, attack: 0.005, ceiling: 0.5, left: 1, right: 1)
        bank.strike(0, level: 0.4)
        var left = [Float](repeating: 0, count: 32), right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in bank.render(left: l.baseAddress!, right: r.baseAddress!) }
        }
        #expect(left.allSatisfy { $0 == 0 })
    }
}

// MARK: - Model

@MainActor
struct CharacterModelTests {

    @Test func layersSavedBeforeTexturesStillDecode() throws {
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","type":"Pink Noise","volume":0.4,"isActive":true},{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FE","type":"Speech Masking","volume":0.6,"maskingStrength":0.6}]"#
        let decoded = try JSONDecoder().decode([SoundSource].self, from: Data(old.utf8))
        #expect(decoded.map(\.type) == [.pinkNoise, .speechMasking])
        #expect(decoded.allSatisfy { $0.character == nil })
        #expect(decoded[1].maskingStrength == 0.6)
    }

    @Test func characterRoundTripsAndIsLeftOutWhenUnset() throws {
        let source = SoundSource(type: .surf, volume: 0.4, character: 0.8)
        let decoded = try JSONDecoder().decode(SoundSource.self, from: JSONEncoder().encode(source))
        #expect(decoded == source)
        let plain = try JSONEncoder().encode(SoundSource(type: .pinkNoise))
        #expect(!String(decoding: plain, as: UTF8.self).contains("character"))
    }

    @Test func characterIsPartOfTheLayer() {
        let source = SoundSource(type: .fan, volume: 0.5, character: 0.5)
        var other = source
        other.character = 0.505
        #expect(source.isSameLayer(as: other))
        other.character = 0.7
        #expect(!source.isSameLayer(as: other))
        // No value plays as the default, so it is the same layer.
        other.character = nil
        #expect(source.isSameLayer(as: other))
    }

    @Test func rawValuesAreFrozen() {
        // Written into saved scenes: these can never change.
        let expected: [SoundType: String] = [
            .rainfall: "Rainfall", .surf: "Surf", .gusts: "Gusts", .fan: "Fan",
            .airplaneCabin: "Airplane Cabin", .singingBowls: "Singing Bowls",
            .windChimes: "Wind Chimes", .greenNoise: "Green Noise",
            .glassPad: "Glass Pad", .deepHum: "Deep Hum"
        ]
        for (type, name) in expected { #expect(type.rawValue == name) }
    }

    @Test func onlyTexturesHaveACharacterControl() {
        let expected: Set<SoundType> = [
            .rainfall, .surf, .gusts, .fan, .airplaneCabin, .singingBowls, .windChimes, .glassPad, .deepHum
        ]
        #expect(Set(SoundType.allCases.filter { $0.characterControl != nil }) == expected)
        #expect(SoundType.surf.characterControl == CharacterControl(title: "Swell", lowLabel: "Calm", highLabel: "Rough"))
    }

    @Test func generatedTypesHaveDistinctIcons() {
        let icons = SoundType.allCases.filter(\.isGenerated).map(\.icon)
        #expect(Set(icons).count == icons.count)
    }

    @Test func subtitleNamesTheControl() {
        #expect(SoundSource(type: .rainfall, character: 0.25).subtitle == "Intensity: 25%")
        #expect(SoundSource(type: .rainfall).subtitle == "Intensity: 50%")
        #expect(SoundSource(type: .greenNoise).subtitle == "Generated live")
    }

    @Test func texturesPaintTheirPlace() {
        let expected: [(SoundType, SeascapeState.Trait)] = [
            (.rainfall, .rain), (.surf, .water), (.gusts, .wind), (.windChimes, .tone), (.singingBowls, .tone),
            (.glassPad, .tone), (.deepHum, .tone),
            (.fan, .noise), (.airplaneCabin, .city), (.greenNoise, .noise)
        ]
        for (type, trait) in expected {
            #expect(SeascapeState.trait(for: SoundSource(type: type)) == trait, "\(type.rawValue)")
        }
    }
}

// MARK: - View model and engine

@MainActor
struct CharacterUpdateTests {

    // Works through its own layer id only: other suites share the engine.
    @Test func engineAppliesCharacterInPlace() throws {
        let engine = AudioEngine.shared
        let id = UUID()
        defer { engine.removeSource(id: id) }

        engine.addSource(id: id, type: .surf, volume: 0.5, character: 0.2)
        #expect(engine.appliedCharacter(for: id) == 0.2)
        let node = try #require(engine.attachedNode(for: id))

        engine.updateCharacter(for: id, value: 0.9)
        #expect(engine.appliedCharacter(for: id) == 0.9)
        #expect(engine.attachedNode(for: id) === node)

        // A layer saved without a value starts at the default.
        engine.addSource(id: id, type: .surf, volume: 0.5)
        #expect(engine.appliedCharacter(for: id) == 0.5)
    }

    @Test func everyTextureHasAGenerator() {
        let engine = AudioEngine.shared
        let types: [SoundType] = [.rainfall, .surf, .gusts, .fan, .airplaneCabin, .singingBowls, .windChimes, .greenNoise, .glassPad, .deepHum]
        for type in types {
            let id = UUID()
            engine.addSource(id: id, type: type, volume: 0.5, character: 0.3)
            #expect(engine.appliedCharacter(for: id) == 0.3, "\(type.rawValue)")
            #expect(engine.attachedNode(for: id) != nil)
            engine.removeSource(id: id)
        }
    }

    @Test func syncUpdatesCharacterWithoutReattaching() async throws {
        let engine = AudioEngine.shared
        // Syncing drops every other layer, so let a suite that is waiting on
        // a decode finish first.
        for _ in 0..<100 where !engine.activeSourceIDs.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
        }
        defer { engine.syncSources([]) }

        var source = SoundSource(type: .gusts, volume: 0.5, character: 0.1)
        engine.syncSources([source])
        let node = try #require(engine.attachedNode(for: source.id))
        source.character = 0.7
        engine.syncSources([source])
        #expect(engine.appliedCharacter(for: source.id) == 0.7)
        #expect(engine.attachedNode(for: source.id) === node)
        source.character = nil
        engine.syncSources([source])
        #expect(engine.appliedCharacter(for: source.id) == 0.5)
        #expect(engine.attachedNode(for: source.id) === node)
    }

    @Test func viewModelStartsAtTheDefaultAndStoresChanges() throws {
        let vm = PlayerViewModel()
        vm.addSource(.rainfall)
        vm.addSource(.greenNoise)
        #expect(vm.activeSources.map(\.character) == [0.5, nil])

        let rain = try #require(vm.activeSources.first)
        vm.updateCharacter(for: rain, value: 0.85)
        #expect(vm.activeSources[0].character == 0.85)
        #expect(vm.activeSources[1].character == nil)

        // A layer that is gone is ignored.
        vm.updateCharacter(for: SoundSource(type: .fan), value: 0.1)
        #expect(vm.activeSources.count == 2)
    }
}
