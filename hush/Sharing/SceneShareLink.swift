import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// "Share Scene" for menus and toolbars: opens the share sheet with a link
/// that carries the scene. Says so when imported sounds have to stay behind,
/// and is disabled when nothing else is in the scene.
struct SceneShareLink: View {
    private let name: String
    private let icon: String
    private let sources: [SoundSource]

    init(scene: Preset) {
        name = scene.name
        icon = scene.icon
        sources = scene.sources
    }

    /// The mix as it is now, including changes not saved to its scene.
    init(currentMixOf player: PlayerViewModel) {
        name = player.currentPreset?.name ?? player.suggestedSceneName
        icon = player.currentPreset?.icon ?? SceneLink.fallbackIcon
        sources = player.activeSources
    }

    var body: some View {
        if let outgoing = SceneLink.outgoing(name: name, icon: icon, sources: sources) {
            ShareLink(
                item: outgoing.url,
                subject: Text(name),
                preview: SharePreview(name, image: ScenePreviewImage(mood: SeascapeState.mood(for: sources)))
            ) {
                // In a menu, a second Text becomes the item's subtitle.
                Text("Share Scene")
                if let note = Self.note(omitted: outgoing.omittedSounds) { Text(note) }
                Image(systemName: "square.and.arrow.up")
            }
        } else {
            Button {} label: {
                Text("Share Scene")
                if !sources.isEmpty { Text("Imported sounds can’t be shared") }
                Image(systemName: "square.and.arrow.up")
            }
            .disabled(true)
        }
    }

    static func note(omitted count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: "Without 1 imported sound"
        default: "Without \(count) imported sounds"
        }
    }
}

/// The share sheet's thumbnail, drawn only when the sheet asks for it.
nonisolated struct ScenePreviewImage: Transferable {
    let mood: SeascapeMood

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { image in
            guard let data = await image.png() else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
    }

    @MainActor
    func png() -> Data? {
        let sketch = SeascapeSketch(palette: .palette(for: mood, isDark: true), isDark: true, altitude: 0.7)
        let renderer = ImageRenderer(content: sketch.frame(width: 240, height: 240))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
