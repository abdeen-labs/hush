import Foundation

enum AudioConstants {
    nonisolated static let sampleRate: Double = 44100.0
    nonisolated static let defaultFadeDuration: TimeInterval = 0.5
    nonisolated static let defaultBinauralCarrier: Float = 200
    nonisolated static let timerFadeOutDuration: TimeInterval = 10.0
    nonisolated static let maxSimultaneousSources = 6
    /// Volume a layer starts at when the user adds it from the mixer. One
    /// value for every add path — samples used to come in at 1.0 while
    /// generators came in at 0.5, so a recorded sound swamped the mix.
    nonisolated static let defaultSourceVolume: Float = 0.5
    nonisolated static let crossfadeDurationMs: Double = 100.0
    nonisolated static let preferredIOBufferFrameCount: Double = 2048.0
    /// Ceiling on the transient memory a single sample decode may allocate
    /// (source + converted PCM buffers). The import duration cap alone
    /// doesn't bound memory: a 600 s stereo file declaring 192 kHz in its
    /// header would decode to ~1 GB and get the app jetsam-killed. 500 MB
    /// admits every sane ambient file (10 min of 48 kHz stereo Float32 is
    /// ~230 MB) while rejecting the pathological ones. Checked at import
    /// (UserSoundLibrary) and again at load (SampleLoopPlayer), since files
    /// are re-read from disk on every playback.
    nonisolated static let maxDecodedSampleBytes: Double = 500_000_000
}

/// UserDefaults keys shared across files. Inline string literals drifted —
/// the same key was retyped in three places for the hidden-presets map alone.
enum PrefsKey {
    nonisolated static let hiddenBuiltInPresets = "hiddenBuiltInPresets"
    nonisolated static let renamedBuiltInPresets = "renamedBuiltInPresets"
    /// The user's scene order, JSON `[UUID]` (`SceneOrderStore`).
    nonisolated static let sceneOrder = "sceneOrder"
    /// IDs of the scenes in Spotlight (`SceneIndexer`).
    nonisolated static let indexedScenes = "indexedScenes"
    nonisolated static let beatSafetySeen = "hasSeenBeatSafetyWarning"
    nonisolated static let driftEnabled = "driftEnabled"
}

enum BinauralRange: String, CaseIterable, Identifiable, Codable {
    case delta = "Delta"
    case theta = "Theta"
    case alpha = "Alpha"
    case smr = "SMR"
    case beta = "Beta"
    case gamma = "Gamma"

    nonisolated var id: String { rawValue }

    nonisolated var frequencyRange: ClosedRange<Float> {
        switch self {
        case .delta: return 1...4
        case .theta: return 4...8
        case .alpha: return 8...13
        case .smr: return 12...15
        case .beta: return 13...30
        case .gamma: return 38...42
        }
    }

    nonisolated var defaultFrequency: Float {
        switch self {
        case .delta: return 2
        case .theta: return 6
        case .alpha: return 10
        case .smr: return 13
        case .beta: return 20
        case .gamma: return 40
        }
    }

    // Describe the sound, not a promised effect — outcome claims
    // ("Peak Cognition") read as health benefits, which the app
    // deliberately doesn't make (see the Settings disclaimer).
    nonisolated var description: String {
        switch self {
        case .delta: return "Slowest pulse (1-4 Hz)"
        case .theta: return "Very slow pulse (4-8 Hz)"
        case .alpha: return "Slow pulse (8-13 Hz)"
        case .smr: return "Gentle pulse (12-15 Hz)"
        case .beta: return "Steady pulse (13-30 Hz)"
        case .gamma: return "Fast shimmer (38-42 Hz)"
        }
    }
}

enum SoundType: String, Codable, CaseIterable, Identifiable {
    case whiteNoise = "White Noise"
    case pinkNoise = "Pink Noise"
    case brownNoise = "Brown Noise"
    case grayNoise = "Gray Noise"
    case binauralBeats = "Binaural Beats"
    case isochronicTones = "Isochronic Tones"
    case monauralBeats = "Monaural Beats"
    case pureTone = "Pure Tone"
    case drone = "Drone"
    case speechMasking = "Speech Masking"
    case greenNoise = "Green Noise"
    case rainfall = "Rainfall"
    case surf = "Surf"
    case gusts = "Gusts"
    case fan = "Fan"
    case airplaneCabin = "Airplane Cabin"
    case singingBowls = "Singing Bowls"
    case windChimes = "Wind Chimes"
    case glassPad = "Glass Pad"
    case deepHum = "Deep Hum"
    // Legacy sample types (kept for backward compat with saved presets)
    case rain = "Rain"
    case ocean = "Ocean"
    case thunder = "Thunder"
    case fire = "Fire"
    case birdsong = "Birdsong"
    case wind = "Wind"
    case stream = "Stream"
    // New: references a SoundAsset by its ID (stored in SoundSource.assetID)
    case sampleAsset = "Sample Asset"

    nonisolated var id: String { rawValue }

    nonisolated var icon: String {
        switch self {
        case .whiteNoise: return "waveform"
        case .pinkNoise: return "waveform.path"
        case .brownNoise: return "water.waves"
        case .grayNoise: return "circle.hexagongrid"
        case .binauralBeats: return "headphones"
        case .isochronicTones: return "metronome.fill"
        case .monauralBeats: return "speaker.wave.2"
        case .pureTone: return "tuningfork"
        case .drone: return "waveform.circle"
        case .speechMasking: return "person.wave.2"
        case .greenNoise: return "leaf"
        case .rainfall: return "cloud.drizzle"
        case .surf: return "surfboard"
        case .gusts: return "wind.circle"
        case .fan: return "fan"
        case .airplaneCabin: return "airplane.circle"
        // A bowl from the side, and tubes hanging from a rail.
        case .singingBowls: return "circle.bottomhalf.filled"
        case .windChimes: return "align.vertical.top"
        case .glassPad: return "circle.hexagonpath"
        case .deepHum: return "dot.radiowaves.right"
        case .rain: return "cloud.rain"
        case .ocean: return "water.waves"
        case .thunder: return "cloud.bolt"
        case .fire: return "flame"
        case .birdsong: return "bird"
        case .wind: return "wind"
        case .stream: return "drop"
        case .sampleAsset: return "music.note"
        }
    }

    nonisolated var isGenerated: Bool {
        switch self {
        case .whiteNoise, .pinkNoise, .brownNoise, .grayNoise,
             .binauralBeats, .isochronicTones, .monauralBeats,
             .pureTone, .drone, .speechMasking,
             .greenNoise, .rainfall, .surf, .gusts, .fan,
             .airplaneCabin, .singingBowls, .windChimes,
             .glassPad, .deepHum:
            return true
        default:
            return false
        }
    }

    /// The steady and pulsing tones, listed under "Brain Sounds".
    nonisolated static let brainSounds: [SoundType] = [
        .binauralBeats, .isochronicTones, .monauralBeats,
        .pureTone, .drone, .deepHum, .glassPad,
    ]

    /// Everything else made live, listed under "Generated".
    nonisolated static let liveSounds: [SoundType] = [
        .whiteNoise, .pinkNoise, .brownNoise, .grayNoise, .greenNoise, .speechMasking,
        .rainfall, .surf, .gusts, .fan, .airplaneCabin, .singingBowls, .windChimes,
    ]

    nonisolated var isBrainSound: Bool { Self.brainSounds.contains(self) }

    /// Whether the layer can sway or orbit. Binaural beats can't: they are
    /// one tone per ear, and moving them would mix the two.
    nonisolated var supportsMotion: Bool { self != .binauralBeats }

    /// The one thing a synthesized texture lets you shape, or nil when the
    /// type has no such control. The value lives in `SoundSource.character`.
    nonisolated var characterControl: CharacterControl? {
        switch self {
        case .rainfall: return CharacterControl(title: "Intensity", lowLabel: "Drizzle", highLabel: "Downpour")
        case .surf: return CharacterControl(title: "Swell", lowLabel: "Calm", highLabel: "Rough")
        case .gusts: return CharacterControl(title: "Gustiness", lowLabel: "Gentle", highLabel: "Wild")
        case .fan: return CharacterControl(title: "Speed", lowLabel: "Low", highLabel: "High")
        case .airplaneCabin: return CharacterControl(title: "Seat", lowLabel: "Front", highLabel: "Rear")
        case .singingBowls, .windChimes: return CharacterControl(title: "Activity", lowLabel: "Sparse", highLabel: "Busy")
        case .glassPad: return CharacterControl(title: "Shimmer", lowLabel: "Soft", highLabel: "Bright")
        case .deepHum: return CharacterControl(title: "Warmth", lowLabel: "Plain", highLabel: "Rich")
        default: return nil
        }
    }

    /// Whether this is a legacy sample type (the original 7 bundled sounds)
    nonisolated var isLegacySample: Bool {
        switch self {
        case .rain, .ocean, .thunder, .fire, .birdsong, .wind, .stream:
            return true
        default:
            return false
        }
    }

    nonisolated var sampleFileName: String? {
        switch self {
        case .rain: return "rain"
        case .ocean: return "ocean"
        case .thunder: return "thunder"
        case .fire: return "fire"
        case .birdsong: return "birdsong"
        case .wind: return "wind"
        case .stream: return "stream"
        default: return nil
        }
    }

    /// The default asset ID to use when a legacy sample type is played.
    /// Maps each legacy type to the best matching asset in the registry.
    nonisolated var defaultAssetID: String? {
        switch self {
        case .rain: return "sample.rain.calming"
        case .ocean: return "moodist.nature.waves"
        case .thunder: return "sample.storm.thunder"
        case .fire: return "sample.fire.crackling"
        case .birdsong: return "sample.birds.morning"
        case .wind: return "moodist.nature.wind"
        case .stream: return "moodist.nature.river"
        default: return nil
        }
    }
}

/// How a layer moves around the listener.
enum LayerMotion: String, Codable, CaseIterable, Identifiable, Sendable {
    case still
    case sway
    case orbit

    nonisolated var id: String { rawValue }

    nonisolated var label: String {
        switch self {
        case .still: return "Still"
        case .sway: return "Sway"
        case .orbit: return "Orbit"
        }
    }

    /// For VoiceOver: what the listener will hear.
    nonisolated var spokenDescription: String {
        switch self {
        case .still: return "Stays in place"
        case .sway: return "Moves slowly from side to side"
        case .orbit: return "Circles around you"
        }
    }
}

/// Names a texture's control and both of its ends.
nonisolated struct CharacterControl: Equatable, Sendable {
    /// Where a layer starts, and what a layer saved without a value means.
    static let defaultValue: Float = 0.5

    let title: String
    let lowLabel: String
    let highLabel: String
}

enum TonePreset: String, CaseIterable, Identifiable, Codable {
    case hz174 = "174 Hz"
    case hz285 = "285 Hz"
    case hz396 = "396 Hz"
    case hz417 = "417 Hz"
    case hz432 = "432 Hz"
    case hz528 = "528 Hz"
    case hz639 = "639 Hz"
    case hz741 = "741 Hz"
    case hz852 = "852 Hz"
    case hz963 = "963 Hz"

    nonisolated var id: String { rawValue }

    nonisolated var frequency: Float {
        switch self {
        case .hz174: return 174
        case .hz285: return 285
        case .hz396: return 396
        case .hz417: return 417
        case .hz432: return 432
        case .hz528: return 528
        case .hz639: return 639
        case .hz741: return 741
        case .hz852: return 852
        case .hz963: return 963
        }
    }

    nonisolated var label: String { rawValue }
}

enum TimerDuration: Int, CaseIterable, Identifiable {
    case fifteen = 15
    case twentyFive = 25
    case thirty = 30
    case fortyFive = 45
    case sixty = 60
    case ninety = 90

    nonisolated var id: Int { rawValue }

    nonisolated var label: String {
        "\(rawValue) min"
    }

    nonisolated var seconds: TimeInterval {
        TimeInterval(rawValue) * 60
    }
}
