import SwiftUI

/// Everything the seascape shader draws from, as one animatable vector:
/// colors, weather, and how high the moon is. Changing it inside
/// `withAnimation` morphs one scene into the next.
///
/// The field order here is the shader's: `Seascape.metal` reads the same
/// indices.
nonisolated struct SeascapeState: Equatable, Sendable {
    /// Number of floats handed to the shader.
    static let count = 40

    var palette: SeascapePalette
    /// 1 = high in the sky, 0 = the icon's pose (half behind the water),
    /// -1 = fully set.
    var altitude: Double = 0
    // Weather, each 0...1.
    var swell: Double = 0.2
    var rain: Double = 0
    var embers: Double = 0
    var mist: Double = 0
    var aurora: Double = 0
    var stars: Double = 1
    var storm: Double = 0
    var lights: Double = 0
    var birds: Double = 0
    // Composition.
    var moonX: Double = 0.5
    /// Back wave's height as a fraction of the view, from the top.
    var horizon: Double = 0.5
    /// Moon radius as a fraction of the view's shorter side.
    var moonRadius: Double = 0.17
    /// 0 = night, 1 = day.
    var daylight: Double = 0

    init(palette: SeascapePalette) {
        self.palette = palette
    }

    /// Reads a mix into a place and its weather. `volumes` drive how strong
    /// each kind of weather is.
    @MainActor init(sources: [SoundSource], isDark: Bool) {
        let weights = Self.weights(for: sources)
        self.init(palette: .palette(for: Self.mood(from: weights), isDark: isDark))

        func level(_ kinds: Trait...) -> Double {
            min(1, kinds.reduce(0) { $0 + (weights[$1] ?? 0) })
        }
        rain = level(.rain)
        storm = level(.thunder)
        embers = level(.fire)
        mist = min(1, level(.wind) + 0.35 * level(.noise))
        aurora = level(.tone)
        lights = level(.city)
        birds = level(.birds)
        swell = min(1, 0.18 + 0.75 * level(.water) + 0.4 * level(.wind) + 0.35 * level(.thunder))
        // Weather hides the stars.
        stars = isDark ? max(0.1, 1 - 0.8 * max(rain, storm) - 0.4 * mist) : 0
        daylight = isDark ? 0 : 1
    }

    // MARK: - Reading a mix

    enum Trait: CaseIterable, Sendable {
        case rain, thunder, water, fire, wind, birds, city, noise, tone
    }

    @MainActor static func trait(for source: SoundSource) -> Trait {
        if let category = source.resolvedAsset?.category {
            switch category {
            case .rain: return .rain
            case .thunder: return .thunder
            case .ocean, .water: return .water
            case .fire: return .fire
            case .wind: return .wind
            case .birds, .animals: return .birds
            case .places, .things, .transport, .urban: return .city
            }
        }
        switch source.type {
        case .rainfall: return .rain
        case .surf: return .water
        case .gusts: return .wind
        // Where the recorded cabins are.
        case .airplaneCabin: return .city
        case .binauralBeats, .isochronicTones, .monauralBeats, .pureTone, .drone,
             .singingBowls, .windChimes, .glassPad, .deepHum: return .tone
        default: return .noise
        }
    }

    @MainActor static func weights(for sources: [SoundSource]) -> [Trait: Double] {
        sources.reduce(into: [:]) { result, source in
            result[trait(for: source), default: 0] += Double(max(0, min(1, source.volume)))
        }
    }

    /// The loudest place wins. Noise only sets the mood when nothing else
    /// does: brown noise under rain is still a rainy night. Tones come next
    /// to last, for the same reason; over a place they light its sky.
    static func mood(from weights: [Trait: Double]) -> SeascapeMood {
        let placed = weights.filter { $0.key != .noise && $0.value > 0.02 }
        // Rain with thunder is a storm whichever of the two is louder.
        if (placed[.thunder] ?? 0) > 0.15, (placed[.fire] ?? 0) < 0.3 { return .storm }
        // A stable order breaks ties, or equal levels would flicker.
        let order: [Trait] = [.fire, .rain, .water, .birds, .city, .wind, .thunder]
        let place = order.filter { (placed[$0] ?? 0) > 0.1 }.max { placed[$0]! < placed[$1]! }
        guard let top = place ?? (placed[.tone] != nil ? .tone : order.first { placed[$0] != nil }) else { return .still }
        switch top {
        case .rain: return .rain
        case .thunder: return .storm
        case .water: return .ocean
        case .fire: return .ember
        case .birds: return .dawn
        case .city: return .dusk
        case .tone: return .aurora
        case .wind, .noise: return .still
        }
    }

    @MainActor static func mood(for sources: [SoundSource]) -> SeascapeMood {
        mood(from: weights(for: sources))
    }

    /// Where the moon sits. Paused it rests half behind the water, as on the
    /// icon; playing it rises; a running timer takes it from high in the sky
    /// to fully set as the time runs out, and there it stays.
    static func altitude(isPlaying: Bool, timerRemaining: Double?, hasSet: Bool = false) -> Double {
        guard isPlaying else { return hasSet ? -1 : 0 }
        guard let timerRemaining else { return 1 }
        return moonset(timerRemaining: timerRemaining)
    }

    /// The moon touches the water halfway through, then sinks slowly enough
    /// that its last edge goes under as the time does. (Its top is level with
    /// the waves near `edge`, long before -1; what's left past that is the
    /// glow.)
    static func moonset(timerRemaining: Double) -> Double {
        let left = max(0, min(1, timerRemaining))
        let edge = -0.28, afterglow = 0.04
        if left >= 0.5 { return left * 2 - 1 }
        if left >= afterglow { return edge * (0.5 - left) / (0.5 - afterglow) }
        return edge + (-1 - edge) * (1 - left / afterglow)
    }

    /// Where the moon and the waterline sit in the view.
    var composition: SeascapeComposition {
        get { SeascapeComposition(moonX: moonX, horizon: horizon, moonRadius: moonRadius) }
        set {
            moonX = newValue.moonX
            horizon = newValue.horizon
            moonRadius = newValue.moonRadius
        }
    }

    func composed(_ composition: SeascapeComposition) -> SeascapeState {
        var state = self
        state.composition = composition
        return state
    }

    // MARK: - Vector form

    var vector: SeascapeVector {
        get {
            var v = [Double]()
            v.reserveCapacity(Self.count)
            for rgb in [palette.skyTop, palette.skyBottom, palette.glow, palette.moon] + palette.waves {
                v += [rgb.red, rgb.green, rgb.blue]
            }
            v += [altitude, swell, rain, embers, mist, aurora, stars, storm, lights, birds,
                  moonX, horizon, moonRadius, daylight]
            v += Array(repeating: 0, count: Self.count - v.count)
            return SeascapeVector(values: v)
        }
        set {
            let v = newValue.values
            guard v.count == Self.count else { return }
            func rgb(_ i: Int) -> SeascapeRGB { SeascapeRGB(v[i * 3], v[i * 3 + 1], v[i * 3 + 2]) }
            palette.skyTop = rgb(0)
            palette.skyBottom = rgb(1)
            palette.glow = rgb(2)
            palette.moon = rgb(3)
            palette.waves = (4..<8).map(rgb)
            altitude = v[24]; swell = v[25]; rain = v[26]; embers = v[27]; mist = v[28]
            aurora = v[29]; stars = v[30]; storm = v[31]; lights = v[32]; birds = v[33]
            moonX = v[34]; horizon = v[35]; moonRadius = v[36]; daylight = v[37]
        }
    }
}

/// The part of a seascape that belongs to the layout around it rather than to
/// the mix. It moves with that layout, at its pace, and never with the weather.
nonisolated struct SeascapeComposition: Equatable, Sendable {
    var moonX: Double
    var horizon: Double
    var moonRadius: Double
}

/// `SeascapeState` flattened for SwiftUI's animation system.
nonisolated struct SeascapeVector: VectorArithmetic, Sendable {
    var values: [Double]

    static var zero: SeascapeVector { SeascapeVector(values: []) }

    /// `zero` has no entries, so a missing entry reads as 0.
    private static func combine(_ a: SeascapeVector, _ b: SeascapeVector, _ op: (Double, Double) -> Double) -> SeascapeVector {
        let count = max(a.values.count, b.values.count)
        return SeascapeVector(values: (0..<count).map { i in
            op(i < a.values.count ? a.values[i] : 0, i < b.values.count ? b.values[i] : 0)
        })
    }

    static func + (a: SeascapeVector, b: SeascapeVector) -> SeascapeVector { combine(a, b, +) }
    static func - (a: SeascapeVector, b: SeascapeVector) -> SeascapeVector { combine(a, b, -) }

    mutating func scale(by rhs: Double) {
        for i in values.indices { values[i] *= rhs }
    }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}
