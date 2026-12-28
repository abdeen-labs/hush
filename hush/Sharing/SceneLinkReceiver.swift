import SwiftData
import SwiftUI

extension View {
    /// Opens `hush://scene` links in this window. A link only ever shows a
    /// confirmation; playing or saving takes a tap.
    ///
    /// - Parameter isReady: false while something covers the window (the
    ///   launch animation); a link that arrives meanwhile waits. It also waits
    ///   for a new listener to finish the welcome.
    ///   - onOpen: runs just before the confirmation shows. A window shows one
    ///   sheet at a time, so close any that hold nothing unsaved; one that
    ///   stays open keeps its place and the confirmation waits.
    ///   - onAdd: runs after a scene is added to My Scenes.
    func opensSceneLinks(
        in player: PlayerViewModel,
        isReady: Bool = true,
        onOpen: @escaping () -> Void = {},
        onAdd: @escaping () -> Void = {}
    ) -> some View {
        modifier(SceneLinkReceiver(player: player, canPresent: isReady, onOpen: onOpen, onAdd: onAdd))
    }
}

private struct SceneLinkReceiver: ViewModifier {
    let player: PlayerViewModel
    let canPresent: Bool
    let onOpen: () -> Void
    let onAdd: () -> Void

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var received: ReceivedScene?
    @State private var showsUnreadable = false

    private var isReady: Bool { canPresent && hasCompletedOnboarding }

    func body(content: Content) -> some View {
        content
            .onOpenURL(perform: open)
            .sheet(item: Binding(
                get: { isReady ? received : nil },
                set: { if isReady { received = $0 } }
            )) { received in
                SceneLinkSheet(link: received.link, player: player, onAdd: onAdd)
            }
            .alert("Can’t open this link", isPresented: Binding(
                get: { isReady && showsUnreadable },
                set: { if isReady { showsUnreadable = $0 } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("It has no sounds this version of Hush can play.")
            }
    }

    private func open(_ url: URL) {
        do throws(SceneLink.ReadError) {
            let link = try SceneLink(url)
            onOpen()
            received = ReceivedScene(link: link)
        } catch {
            showsUnreadable = error == .unreadable
        }
    }

    private struct ReceivedScene: Identifiable {
        let link: SceneLink
        var id: UUID { link.scene.id }
    }
}

extension SceneLink {
    /// The user's own copy of this scene, if they already have it: same name,
    /// same mix.
    static func existing(_ scene: Preset, in scenes: [Preset]) -> Preset? {
        scenes.first { $0.name == scene.name && SoundSource.mixesMatch($0.sources, scene.sources) }
    }

    /// Adds the scene to My Scenes as a new entry.
    static func add(_ scene: Preset, to context: ModelContext) {
        let saved = SavedPreset(name: scene.name, icon: scene.icon, sources: scene.sources)
        // Keep the ID, so playing it before or after adding is one scene.
        saved.stableID = scene.id
        context.insert(saved)
    }
}

/// What a scene link opens: the scene's portrait, its sounds, and a choice.
struct SceneLinkSheet: View {
    let link: SceneLink
    let player: PlayerViewModel
    var onAdd: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    /// The scene in the user's list, once there is one.
    @State private var owned: Preset?

    private var scene: Preset { link.scene }

    private var roomForMoon: CGFloat {
        #if os(macOS)
        96
        #else
        176
        #endif
    }

    private var palette: SeascapePalette {
        .palette(for: SeascapeState.mood(for: scene.sources), isDark: colorScheme == .dark)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(scene.name)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, 44)
                    .padding(.bottom, roomForMoon)

                SceneLinkSounds(link: link)
            }
            .padding(24)
            .padding(.top, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { actions }
        .background {
            SceneArt(sources: scene.sources, id: scene.id, moonX: 0.74, horizon: 0.36)
                .ignoresSafeArea()
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .frame(width: 44, height: 44)
                    .hushGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
            .padding(16)
        }
        .onAppear { owned = SceneLink.existing(scene, in: player.resolvedScenes()) }
        #if os(macOS)
        .frame(width: 400, height: 540)
        #else
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        #endif
    }

    private var actions: some View {
        // Side by side when the words fit, stacked at large text sizes.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(spacing: 12) { buttons }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    @ViewBuilder private var buttons: some View {
        Button {
            SceneLink.add(scene, to: modelContext)
            onAdd()
            withAnimation(HushMotion.standard) { owned = scene }
        } label: {
            label(owned == nil ? "Add to My Scenes" : "In My Scenes",
                  systemImage: owned == nil ? "plus" : "checkmark")
                .foregroundStyle(HushPalette.textPrimary)
                .hushGlass(in: Capsule(), interactive: owned == nil)
        }
        .buttonStyle(.plain)
        .disabled(owned != nil)
        // Takes what Play leaves, so neither label is cut short.
        .layoutPriority(1)

        Button {
            player.startScene(owned ?? scene)
            dismiss()
        } label: {
            label("Play", systemImage: "play.fill")
                .frame(minWidth: 112)
                .foregroundStyle(HushPalette.onAccent)
                .background(palette.moon.color, in: Capsule())
        }
        .buttonStyle(HushPrimaryButtonStyle())
        .keyboardShortcut(.defaultAction)
    }

    private func label(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
    }
}

private struct SceneLinkSounds: View {
    let link: SceneLink

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(link.scene.sources) { source in
                HStack(spacing: 14) {
                    Image(systemName: source.displayIcon)
                        .font(.body.weight(.medium))
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    Text(source.displayName)
                        .font(.body.weight(.medium))
                    Spacer(minLength: 8)
                    Text(Double(source.volume), format: .percent.precision(.fractionLength(0)))
                        .font(.subheadline)
                        .monospacedDigit()
                }
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
            }
            if let note {
                Text(note)
                    .font(.footnote)
                    .padding(.vertical, 11)
            }
        }
        .foregroundStyle(HushPalette.textPrimary)
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        // Tinted toward the page, so the rows read over the brightest wave.
        .hushGlass(
            in: RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous),
            tint: HushPalette.surface.opacity(0.5)
        )
    }

    private var note: String? {
        switch link.skippedSounds {
        case 0: nil
        case 1: "1 more sound isn’t available here"
        default: "\(link.skippedSounds) more sounds aren’t available here"
        }
    }
}
