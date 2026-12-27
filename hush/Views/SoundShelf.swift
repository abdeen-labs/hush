import SwiftUI

/// One shelf of the sound library: a category of recordings, or a family of
/// generators, with the mood it paints.
struct SoundShelf: Identifiable {
    enum Kind: Hashable {
        case generated
        case brainSounds
        case category(SoundCategory)
    }

    let kind: Kind
    let sounds: [PickerSound]

    var id: String {
        switch kind {
        case .generated: "generated"
        case .brainSounds: "brainSounds"
        case .category(let category): category.rawValue
        }
    }

    var title: String {
        switch kind {
        case .generated: "Generated"
        case .brainSounds: "Brain Sounds"
        case .category(let category): category.rawValue
        }
    }

    /// Short enough for a chip.
    var shortTitle: String {
        switch kind {
        case .category(.ocean): "Ocean"
        case .category(.thunder): "Thunder"
        case .category(.fire): "Fire"
        case .category(.urban): "City"
        default: title
        }
    }

    var icon: String {
        switch kind {
        case .generated: "waveform"
        case .brainSounds: "tuningfork"
        case .category(.ocean): "water.waves"
        case .category(let category): category.icon
        }
    }

    var note: String? {
        kind == .brainSounds ? "Best with headphones" : nil
    }

    /// A one-layer mix of this shelf, for its picture. Weather is quieter
    /// than in a real mix: a full downpour in a strip this small is noise.
    var artSources: [SoundSource] {
        guard var source = sounds.first?.previewSource else { return [] }
        if kind != .brainSounds { source.volume = 0.3 }
        return [source]
    }

    var mood: SeascapeMood { SeascapeState.mood(for: artSources) }
}

extension PickerSound {
    /// This sound as a full-volume layer: what decides its mood.
    var previewSource: SoundSource {
        switch self {
        case .generated(let type): SoundSource(type: type, volume: 1)
        case .asset(let asset): SoundSource(asset: asset, volume: 1)
        }
    }

    var mood: SeascapeMood {
        // By category, not `previewSource`: that looks the asset up again,
        // and an import may not be in the registry yet.
        switch self {
        case .generated: return SeascapeState.mood(for: [previewSource])
        case .asset(let asset): return asset.category.mood
        }
    }
}

extension SoundCategory {
    /// The place a sound of this category paints.
    var mood: SeascapeMood { Self.moods[self] ?? .still }

    /// Read off a bundled sound of each category, so the seascape's own
    /// rules stay the only ones.
    private static let moods: [SoundCategory: SeascapeMood] = {
        var moods: [SoundCategory: SeascapeMood] = [:]
        for asset in SoundAssetRegistry.bundled where moods[asset.category] == nil {
            moods[asset.category] = SeascapeState.mood(for: [SoundSource(asset: asset, volume: 1)])
        }
        return moods
    }()
}

/// The library as the picker shows it. Pure, so tests can read it.
enum SoundLibraryShelves {
    /// Familiar sounds first, and moods that differ from their neighbors.
    static let order: [SoundShelf.Kind] = [
        .category(.rain), .category(.fire), .category(.ocean), .generated,
        .brainSounds, .category(.birds), .category(.places), .category(.thunder),
        .category(.transport), .category(.water), .category(.things),
        .category(.animals), .category(.urban), .category(.wind),
    ]

    static let all: [SoundShelf] = order.map { kind in
        SoundShelf(kind: kind, sounds: sounds(in: kind))
    }

    private static func sounds(in kind: SoundShelf.Kind) -> [PickerSound] {
        switch kind {
        case .generated: SoundType.liveSounds.map(PickerSound.generated)
        case .brainSounds: SoundType.brainSounds.map(PickerSound.generated)
        case .category(let category):
            SoundAssetRegistry.bundled.filter { $0.category == category }.map(PickerSound.asset)
        }
    }

    /// Where a sound lives, for cards shown away from their shelf.
    static func shelfName(of sound: PickerSound) -> String {
        switch sound {
        case .asset(let asset):
            return asset.isUserImported ? "Imported" : asset.category.rawValue
        case .generated:
            return all.first { $0.sounds.contains(sound) }?.title ?? "Generated"
        }
    }

    /// The same, short enough for a card's second line.
    static func caption(for sound: PickerSound) -> String {
        if case .asset(let asset) = sound, asset.isUserImported { return "Imported" }
        return all.first { $0.sounds.contains(sound) }?.shortTitle ?? shelfName(of: sound)
    }

    /// Name matches first, then everything on a shelf whose name matches, so
    /// "city" finds the traffic too. Imports lead each group.
    static func search(_ query: String, imports: [SoundAsset]) -> [PickerSound] {
        let library = imports.map(PickerSound.asset) + all.flatMap(\.sounds)
        let named = library.filter { SoundSearch.matches($0.title, query: query) }
        let found = Set(named.map(\.id))
        let shelved = library.filter {
            !found.contains($0.id) && SoundSearch.matches(shelfName(of: $0), query: query)
        }
        return named + shelved
    }
}

/// What tapping a card does, given what's in the mix.
enum SoundTap: Equatable {
    case add
    /// Every layer playing this sound; a saved scene can hold it twice.
    case remove([SoundSource])
    /// In the mix, and the caller can't take layers out.
    case alreadyAdded
    case mixFull

    static func action(
        for sound: PickerSound,
        in sources: [SoundSource],
        canRemove: Bool,
        limit: Int = AudioConstants.maxSimultaneousSources
    ) -> SoundTap {
        let layers = sources.filter { sound.isActive(in: [$0]) }
        if !layers.isEmpty { return canRemove ? .remove(layers) : .alreadyAdded }
        return sources.count < limit ? .add : .mixFull
    }
}
