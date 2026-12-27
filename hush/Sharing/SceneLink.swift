import Foundation

/// A scene as a link:
/// `https://hush.abdeen.dev/scene#v=1&n=Rainy%20Night&i=moon.fill&s=rain:60&s=brown-noise:40`.
///
/// The link carries the whole scene after the `#`, which browsers never send,
/// so no server sees what's in it. With Hush installed it opens here; without,
/// it opens a page that shows the scene and where to get Hush. That page
/// opens the app through the same fields as `hush://scene?…`.
///
///     v   format version
///     n   name
///     i   SF Symbol
///     s   one layer, repeated: sound:level[:setting…]
///         sound    a bundled sound's ID, or a generated sound's name
///         level    0–100
///         setting  r<range>, h<beat Hz>, t<tone Hz>, m<masking 0–100>,
///                  c<character 0–100>, p<path: sway or orbit>
///
/// Anyone can write a link, so reading one trusts nothing: sizes are capped,
/// numbers are clamped, and only sounds and icons Hush ships get through.
/// Fields and settings it doesn't know are ignored, so newer links still open.
struct SceneLink {
    static let version = 1
    static let scheme = "hush"
    static let host = "scene"
    static let webHost = "hush.abdeen.dev"
    static let webPath = "/scene"

    /// Whole link, in bytes. The longest link Hush writes is well under this.
    static let maxLength = 2048
    static let maxNameLength = 40
    static let maxLayers = AudioConstants.maxSimultaneousSources
    static let fallbackName = "Shared Scene"
    static let fallbackIcon = "waveform"

    /// The scene in the link, under an ID of its own: adding it can never
    /// land on a scene that's already there.
    let scene: Preset
    /// Sounds in the link this version of Hush can't play.
    let skippedSounds: Int

    enum ReadError: Error, Equatable {
        /// Not a scene link at all.
        case notASceneLink
        /// A scene link with nothing in it Hush can play.
        case unreadable
    }

    // MARK: - Reading

    static func isSceneLink(_ url: URL) -> Bool {
        fields(of: url) != nil
    }

    /// The scene's fields, still percent-encoded: the query of an app link,
    /// the fragment of a web link. Nil for any other URL.
    private static func fields(of url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch (parts.scheme?.lowercased(), parts.host?.lowercased()) {
        case (scheme, host):
            return parts.percentEncodedQuery ?? ""
        case ("https", webHost) where parts.path == webPath || parts.path == webPath + "/":
            return parts.percentEncodedFragment ?? ""
        default:
            return nil
        }
    }

    init(_ url: URL) throws(ReadError) {
        // Length first: nothing below runs on an oversized string.
        guard url.absoluteString.utf8.count <= Self.maxLength else {
            throw Self.isSceneLink(url) ? .unreadable : .notASceneLink
        }
        guard let fields = Self.fields(of: url) else { throw .notASceneLink }

        var query = URLComponents()
        query.percentEncodedQuery = fields
        let items = query.queryItems ?? []
        func first(_ name: String) -> String? { items.first { $0.name == name }?.value }

        let layers = items.filter { $0.name == "s" }.map { $0.value ?? "" }
        let sources = layers.compactMap { Self.source(from: $0) }
        let kept = Array(sources.prefix(Self.maxLayers))
        guard !kept.isEmpty else { throw .unreadable }

        let name = Self.cleanName(first("n") ?? "")
        let icon = first("i").flatMap { Self.knownIcons.contains($0) ? $0 : nil }
        scene = Preset(
            name: name.isEmpty ? Self.fallbackName : name,
            icon: icon ?? Self.fallbackIcon,
            sources: kept,
            isBuiltIn: false
        )
        skippedSounds = layers.count - kept.count
    }

    /// Icons a scene can have: the ones Hush offers and the ones it ships.
    private static let knownIcons = Set(PlayerViewModel.sceneIconChoices + Preset.builtIn.map(\.icon))

    private static let bundledSounds = Set(SoundAssetRegistry.bundled.map(\.id))

    private static func source(from layer: String) -> SoundSource? {
        let fields = layer.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard let sound = fields.first else { return nil }

        var source: SoundSource
        if let type = typesByToken[sound] {
            source = SoundSource(type: type)
        } else if bundledSounds.contains(sound) {
            source = SoundSource(type: .sampleAsset, assetID: sound)
        } else {
            return nil
        }
        source.volume = fields.count > 1
            ? percent(fields[1]) ?? AudioConstants.defaultSourceVolume
            : AudioConstants.defaultSourceVolume

        var settings: [Character: String] = [:]
        for field in fields.dropFirst(2) {
            guard let key = field.first, settings[key] == nil else { continue }
            settings[key] = String(field.dropFirst())
        }
        switch source.type {
        case .binauralBeats, .isochronicTones, .monauralBeats:
            source.binauralRange = settings["r"].flatMap { token in
                BinauralRange.allCases.first { $0.rawValue.lowercased() == token }
            }
            source.binauralFrequency = settings["h"].flatMap(number).map {
                clamp($0, to: source.binauralRange?.frequencyRange ?? beatLimits)
            }
        case .pureTone, .drone:
            source.toneFrequency = clamp(
                settings["t"].flatMap(number) ?? TonePreset.hz432.frequency, to: toneLimits
            )
        case .speechMasking:
            source.maskingStrength = settings["m"].flatMap(percent) ?? 0.5
        default:
            if source.type.characterControl != nil { source.character = settings["c"].flatMap(percent) }
        }
        if source.type.supportsMotion, let motion = settings["p"].flatMap(LayerMotion.init), motion != .still {
            source.motion = motion
        }
        return source
    }

    private static let beatLimits: ClosedRange<Float> = {
        let ranges = BinauralRange.allCases.map(\.frequencyRange)
        return ranges.map(\.lowerBound).min()!...ranges.map(\.upperBound).max()!
    }()

    private static let toneLimits: ClosedRange<Float> = {
        let tones = TonePreset.allCases.map(\.frequency)
        return tones.min()!...tones.max()!
    }()

    private nonisolated static func clamp(_ value: Float, to limits: ClosedRange<Float>) -> Float {
        min(limits.upperBound, max(limits.lowerBound, value))
    }

    /// Plain decimal numbers only: `Float("nan")` and `Float("1e9")` parse.
    private nonisolated static func number(_ text: String) -> Float? {
        guard text.count <= 12, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }),
              let value = Float(text), value.isFinite else { return nil }
        return value
    }

    /// "40" as 0.4, clamped to 0...1.
    private nonisolated static func percent(_ text: String) -> Float? {
        number(text).map { clamp($0 / 100, to: 0...1) }
    }

    /// One line of visible text. Drops control characters and the invisible
    /// ones that can reorder or hide text, but keeps the joiners emoji and
    /// some scripts need.
    static func cleanName(_ raw: String) -> String {
        let joiners: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]
        var visible = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars.prefix(maxLength) {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator:
                visible.append(" ")
            case .format where !joiners.contains(scalar):
                continue
            case .privateUse, .surrogate, .unassigned:
                continue
            default:
                visible.append(scalar)
            }
        }
        // Counted in scalars as well: one character can carry hundreds of
        // stacked accents.
        var name = ""
        var scalars = 0
        for character in String(visible).split(separator: " ").joined(separator: " ").prefix(maxNameLength) {
            scalars += character.unicodeScalars.count
            guard scalars <= maxNameLength * 2 else { break }
            name.append(character)
        }
        return name.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Writing

    /// A link to send, and what it had to leave behind.
    struct Outgoing: Equatable {
        let url: URL
        /// Imported sounds: the files are on this device only.
        let omittedSounds: Int
    }

    /// Nil when nothing in the scene can travel.
    static func outgoing(name: String, icon: String, sources: [SoundSource]) -> Outgoing? {
        let sources = sources.prefix(maxLayers)
        let layers = sources.compactMap { layer(for: $0) }
        guard !layers.isEmpty else { return nil }

        var fields = [("v", String(version))]
        let name = cleanName(name)
        if !name.isEmpty { fields.append(("n", name)) }
        if knownIcons.contains(icon) { fields.append(("i", icon)) }
        fields += layers.map { ("s", $0) }

        let query = fields
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: unescaped) ?? "")" }
            .joined(separator: "&")
        guard let url = URL(string: "https://\(webHost)\(webPath)#\(query)") else { return nil }
        return Outgoing(url: url, omittedSounds: sources.count - layers.count)
    }

    static func outgoing(_ scene: Preset) -> Outgoing? {
        outgoing(name: scene.name, icon: scene.icon, sources: scene.sources)
    }

    private static func layer(for source: SoundSource) -> String? {
        let sound: String
        if !source.type.isGenerated, let assetID = source.assetID {
            guard bundledSounds.contains(assetID) else { return nil }
            sound = assetID
        } else if source.type != .sampleAsset {
            sound = token(for: source.type)
        } else {
            return nil
        }

        var fields = [sound, percentText(source.volume)]
        switch source.type {
        case .binauralBeats, .isochronicTones, .monauralBeats:
            if let range = source.binauralRange { fields.append("r" + range.rawValue.lowercased()) }
            if let beat = source.binauralFrequency { fields.append("h" + hertzText(beat)) }
        case .pureTone, .drone:
            if let tone = source.toneFrequency { fields.append("t" + hertzText(tone)) }
        case .speechMasking:
            if let strength = source.maskingStrength { fields.append("m" + percentText(strength)) }
        default:
            if source.type.characterControl != nil, let character = source.character {
                fields.append("c" + percentText(character))
            }
        }
        if source.effectiveMotion != .still { fields.append("p" + source.effectiveMotion.rawValue) }
        return fields.joined(separator: ":")
    }

    /// Derived from the raw value, which saved scenes already depend on, so a
    /// new generated sound travels without being listed here.
    private static func token(for type: SoundType) -> String {
        type.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    private static let typesByToken: [String: SoundType] = Dictionary(
        uniqueKeysWithValues: SoundType.allCases.filter { $0 != .sampleAsset }.map { (token(for: $0), $0) }
    )

    private static func percentText(_ value: Float) -> String {
        guard value.isFinite else { return "0" }
        return String(Int((clamp(value, to: 0...1) * 100).rounded()))
    }

    /// Up to two decimals, no trailing zeros, "." in every locale.
    private static func hertzText(_ value: Float) -> String {
        guard value.isFinite else { return "0" }
        let hundredths = Int((clamp(value, to: 0...20_000) * 100).rounded())
        let (whole, rest) = hundredths.quotientAndRemainder(dividingBy: 100)
        if rest == 0 { return String(whole) }
        let decimals = rest < 10 ? "0\(rest)" : String(rest)
        return "\(whole).\(decimals.hasSuffix("0") ? String(decimals.dropLast()) : decimals)"
    }

    /// Unreserved characters plus ":", which is legal in a query. "+" is
    /// escaped: some apps turn a bare one into a space.
    private static let unescaped = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:"
    )
}
