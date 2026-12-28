#if os(iOS)
import Accessibility
import SwiftUI
import SwiftData

/// The main screen: the mix's seascape, with its controls floating on it.
///
/// Reads as little of the view model as it can. Dragging a fader rewrites
/// `activeSources` many times a second, so the views that need it (the hero,
/// the layers, the dock) read it themselves.
struct PlayerView: View {
    @Bindable var viewModel: PlayerViewModel
    @Bindable var window: WindowState
    /// Onboarding's sea, when it was just here: this one carries on from it.
    var opening: SeascapeOpening?

    /// The controls come up over a sea that's already there.
    @State private var hasSurfaced = false
    @State private var showSaveScene = false
    @State private var sceneName = ""
    @State private var sceneIcon = "star.fill"
    /// Bumped on every completed save so the success haptic fires once.
    @State private var saveFeedbackCount = 0
    /// The scene just hidden, while its Undo toast is up.
    @State private var hiddenSceneUndo: HiddenSceneUndo?
    /// The timer sheet opens on the duration picker (chip long press) rather
    /// than the countdown.
    @State private var timerSheetChoosesDuration = false
    @State private var showAddSound = false

    // Sheet heights, to know when one hides the sea.
    @State private var timerDetent: PresentationDetent = .medium
    @State private var isSceneEditorOpen = false

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Measured screen and fold position; picks one column or two panes.
    @State private var paneGeometry = PlayerPaneGeometry()
    @State private var bannerHeight: CGFloat = 0
    @State private var scroll = PlayerScroll()

    /// Single column: keeps the scene grid still while the mix above it
    /// resizes for a newly loaded scene.
    @State private var scrollPosition = ScrollPosition()
    @State private var sceneListAnchor = SceneListAnchor()

    private static let settingsButtonSize: CGFloat = 44

    private var contentMaxWidth: CGFloat {
        sizeClass == .regular ? 600 : .infinity
    }

    private var paneLayout: PlayerPaneLayout {
        PlayerPaneLayout.resolve(
            isRegularWidth: sizeClass == .regular,
            containerWidth: paneGeometry.width,
            folds: paneGeometry.folds
        )
    }

    private var composition: PlayerComposition {
        var paneWidth = paneGeometry.width
        if case let .split(leading, _, _) = paneLayout { paneWidth = leading }
        // The moon centers over the content, not the glass: iPhone Duo's
        // outer screen has its status area down one side.
        return PlayerComposition(
            screen: paneGeometry.screen, topInset: paneGeometry.safeArea.top,
            paneX: paneGeometry.safeArea.leading, paneWidth: paneWidth
        )
    }

    /// Whether the scene's name fits on the first wave. Larger text (or a
    /// request for more contrast) gets a dimmed sea and plain colors.
    private var isTitleOnWave: Bool {
        !dynamicTypeSize.isAccessibilitySize && contrast == .standard
    }

    /// A full-height sheet covers the whole screen on a phone. On iPad the
    /// sea stays in view around it.
    private var isSeaCovered: Bool {
        guard sizeClass == .compact else { return false }
        return window.showSettings
            || isSceneEditorOpen
            || (window.showTimer && timerDetent == .large)
            || showAddSound
    }

    /// One window at a time: the player, and so its alert, is shared.
    private var showsAlerts: Bool { viewModel.alertWindow == window.id }

    var body: some View {
        let layout = paneLayout
        let isSplit = layout != .singleColumn

        ZStack {
            PlayerBackdrop(
                viewModel: viewModel,
                composition: composition,
                scroll: scroll,
                isAlwaysDimmed: !isTitleOnWave,
                isVisible: !isSeaCovered,
                opening: opening
            )

            Group {
                switch layout {
                case .singleColumn:
                    singleColumn
                case let .split(leading, gutter, trailing):
                    // Split at the fold (iPhone Duo) or down the middle
                    // (iPad): no control ever straddles the crease.
                    HStack(spacing: 0) {
                        playerPane
                            .frame(width: leading)
                        Color.clear
                            .frame(width: gutter)
                            .accessibilityHidden(true)
                        scenesPane
                            .frame(width: trailing)
                    }
                }
            }
            .opacity(opening == nil || hasSurfaced ? 1 : 0)

            PlayerTopFade(
                viewModel: viewModel,
                scroll: scroll,
                topInset: paneGeometry.safeArea.top,
                isAlwaysOn: isSplit
            )
        }
        .onGeometryChange(for: PlayerPaneGeometry.self) { proxy in
            PlayerPaneGeometry(
                width: proxy.size.width,
                height: proxy.size.height,
                safeArea: proxy.safeAreaInsets,
                folds: PlayerPaneLayout.foldFrames(in: proxy)
            )
        } action: { geometry in
            paneGeometry = geometry
        }
        // A sheet's keyboard mustn't squeeze the composition behind it.
        .ignoresSafeArea(.keyboard)
        .modifier(PlayerHaptics(viewModel: viewModel, saveFeedbackCount: saveFeedbackCount))
        .tint(HushPalette.accentSoft)
        .task {
            // Once the moon is clear of where the title goes.
            withAnimation(.easeOut(duration: 0.6).delay(reduceMotion ? 0 : 0.35)) { hasSurfaced = true }
        }
        // One toast at a time, newest wins: a fresh layer removal
        // replaces a pending hidden-scene undo.
        .onChange(of: viewModel.lastRemovedLayer?.id) { _, id in
            if id != nil { hiddenSceneUndo = nil }
        }
        .sheet(isPresented: $window.showTimer) {
            TimerView(viewModel: viewModel, choosingDuration: timerSheetChoosesDuration)
                .presentationDetents([.medium, .large], selection: $timerDetent)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $window.showSettings) {
            SettingsView(viewModel: viewModel)
        }
        .sheet(isPresented: $showAddSound) {
            SoundPickerGrid(activeSources: viewModel.activeSources) { type in
                viewModel.addSource(type)
            } onSelectAsset: { asset in
                viewModel.addAsset(asset)
            } onRemove: { source in
                viewModel.removeSource(source)
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSaveScene) {
            SaveSceneSheet(
                name: $sceneName,
                icon: $sceneIcon,
                sources: viewModel.activeSources,
                iconChoices: PlayerViewModel.sceneIconChoices,
                onSave: saveNewScene
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .alert(
            viewModel.activeAlert?.title ?? "",
            isPresented: Binding(
                get: { showsAlerts && viewModel.activeAlert != nil },
                // An alert leaving for another window isn't a dismissal.
                set: { if !$0, showsAlerts { viewModel.dismissActiveAlert() } }
            ),
            presenting: viewModel.activeAlert
        ) { _ in
            Button("OK") {}
        } message: { alert in
            Text(alert.message)
        }
    }

    // MARK: - Layouts

    /// iPhone, iPhone Duo closed, and any space too narrow (or folded the
    /// wrong way) for two panes.
    private var singleColumn: some View {
        ScrollView {
            VStack(spacing: 32) {
                mix
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { old, new in
                        keepScenesInPlace(mixGrewBy: new - old)
                    }
                presetSelector(headerTrailingInset: 0)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .overlay(alignment: .topTrailing) {
                settingsButton
                    .padding(.trailing, 16)
                    .padding(.top, 8)
            }
            .frame(maxWidth: contentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
            // A reference write, not @State: this runs every scroll frame.
            sceneListAnchor.geometry = geometry
        }
        // Come back from the split at the top, as the sea expects.
        .onDisappear { scrollPosition = ScrollPosition(edge: .top) }
        .modifier(MixPaneChrome(scroll: scroll) { bottomBar } banner: { warningBanner })
    }

    /// Leading pane in the split: the mix and its transport.
    private var playerPane: some View {
        ScrollView {
            mix
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .modifier(MixPaneChrome(scroll: scroll) { bottomBar } banner: { warningBanner })
    }

    /// Trailing pane in the split: the scenes, scrolling on their own, with
    /// Settings at the end of their header row.
    private var scenesPane: some View {
        ScrollView {
            presetSelector(headerTrailingInset: Self.settingsButtonSize + 4)
                .overlay(alignment: .topTrailing) { settingsButton }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
    }

    private var mix: some View {
        VStack(spacing: 14) {
            SceneHero(
                viewModel: viewModel,
                composition: composition,
                scroll: scroll,
                topInset: paneGeometry.safeArea.top + bannerHeight,
                isTitleOnWave: isTitleOnWave,
                showsCountdown: viewModel.activeWarning == nil
            )
            MixLayers(viewModel: viewModel)
            MixActions(
                viewModel: viewModel,
                onAdd: { showAddSound = true },
                onSaveNew: presentSaveScene,
                onUpdate: updateCurrentScene
            )
        }
    }

    private func presetSelector(headerTrailingInset: CGFloat) -> some View {
        PresetSelector(
            onSelect: { preset in
                sceneListAnchor.armForSceneSwap()
                viewModel.startScene(preset)
            },
            onRandom: {
                sceneListAnchor.armForSceneSwap()
                viewModel.randomMix()
            },
            onDelete: { preset in viewModel.handlePresetDeleted(preset) },
            selectedPreset: viewModel.currentPreset,
            isPlaying: viewModel.isPlaying,
            onRename: { id, name in viewModel.handlePresetRenamed(id: id, newName: name) },
            onHide: { preset in showHiddenSceneUndo(for: preset) },
            headerTrailingInset: headerTrailingInset,
            isEditorOpen: $isSceneEditorOpen
        )
        // The scroll view around it hides its own indicators. The selector's
        // sheets would inherit that.
        .scrollIndicators(.automatic)
    }

    /// Scrolls away with the content it sits on, so it never covers a fader
    /// or a poster's menu.
    private var settingsButton: some View {
        Button { window.showSettings = true } label: {
            Image(systemName: "gearshape")
                .font(.body.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .foregroundStyle(HushPalette.textPrimary)
                .frame(width: Self.settingsButtonSize, height: Self.settingsButtonSize)
                .hushGlass(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(HushPressButtonStyle())
        .accessibilityLabel("Settings")
    }

    @ViewBuilder
    private var warningBanner: some View {
        if let warning = viewModel.activeWarning {
            HushBanner(
                icon: warning.icon,
                title: warning.title,
                message: warning.message,
                accent: warning.accent
            ) {
                viewModel.dismissWarning()
            }
            .frame(maxWidth: contentMaxWidth)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bannerHeight = $0 }
            .onDisappear { bannerHeight = 0 }
            .transition(reduceMotion
                        ? .opacity
                        : .move(edge: .top).combined(with: .opacity))
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            undoToast
            TransportDock(viewModel: viewModel, onSkip: holdScenesIfReading) { choosingDuration in
                timerSheetChoosesDuration = choosingDuration
                timerDetent = .medium
                window.showTimer = true
            }
        }
        // A home indicator already holds the dock off the edge.
        .padding(.bottom, paneGeometry.safeArea.bottom > 0 ? 0 : 8)
        .frame(maxWidth: .infinity)
        .background { DockShade(viewModel: viewModel, meltsTrailing: paneLayout != .singleColumn) }
        .animation(reduceMotion ? nil : HushMotion.standard, value: undoToastID)
    }

    // MARK: - Undo Toast

    /// Identity of whichever toast is up, for the show/hide animation.
    private var undoToastID: UUID? {
        viewModel.lastRemovedLayer?.id ?? hiddenSceneUndo?.id
    }

    /// At most one toast. Each undoable action clears the other's record
    /// (newest wins), so the order here only matters within a frame.
    @ViewBuilder
    private var undoToast: some View {
        if let removed = viewModel.lastRemovedLayer {
            let name = removed.source.displayName
            UndoToast(
                id: removed.id,
                icon: removed.source.displayIcon,
                message: "Removed \(name)",
                announcement: "\(name) removed. Undo is available.",
                undoAccessibilityLabel: "Undo remove \(name)",
                onUndo: { undoRemoveLayer(removed) },
                onExpire: {
                    // Transient: the sound picker is the lasting way back.
                    guard viewModel.lastRemovedLayer?.id == removed.id else { return }
                    viewModel.discardRemovedLayer()
                }
            )
        } else if let hidden = hiddenSceneUndo {
            UndoToast(
                id: hidden.id,
                icon: "eye.slash",
                message: "\u{201C}\(hidden.preset.name)\u{201D} hidden",
                announcement: "\(hidden.preset.name) hidden. Undo is available.",
                undoAccessibilityLabel: "Undo hide \(hidden.preset.name)",
                onUndo: { undoHide(hidden) },
                onExpire: {
                    // Transient: Settings → Show Hidden Scenes is the
                    // lasting way back.
                    guard hiddenSceneUndo?.id == hidden.id else { return }
                    hiddenSceneUndo = nil
                }
            )
        }
    }

    private func showHiddenSceneUndo(for preset: Preset) {
        // Newest wins: a pending layer undo leaves with its toast.
        viewModel.discardRemovedLayer()
        hiddenSceneUndo = HiddenSceneUndo(
            preset: preset,
            wasLoaded: viewModel.currentPreset?.id == preset.id
        )
    }

    private func undoHide(_ undo: HiddenSceneUndo) {
        withAnimation(reduceMotion ? HushMotion.quick : HushMotion.standard) {
            BuiltInSceneStore.unhide(undo.preset.id)
        }
        // Hiding the loaded scene dropped it to "Custom Mix"; put it back.
        if undo.wasLoaded, viewModel.currentPreset == nil {
            viewModel.currentPreset = undo.preset
        }
        hiddenSceneUndo = nil
        AccessibilityNotification.Announcement("\(undo.preset.name) is back").post()
    }

    private func undoRemoveLayer(_ removed: RemovedLayer) {
        let name = removed.source.displayName
        if viewModel.undoRemoveLayer() {
            AccessibilityNotification.Announcement("\(name) is back").post()
        } else {
            // The mix filled up since the removal; the toast is gone either way.
            AccessibilityNotification.Announcement("The mix is full, so \(name) couldn't come back").post()
        }
    }

    // MARK: - Saving

    private func presentSaveScene() {
        sceneName = viewModel.suggestedSceneName
        showSaveScene = true
    }

    private func saveNewScene() {
        // Trimmed like Rename: an all-spaces name isn't a name.
        let name = sceneName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        viewModel.saveCurrentAsPreset(name: name, icon: sceneIcon, context: modelContext)
        sceneName = ""
        sceneIcon = "star.fill"
        showSaveScene = false
        confirmSave("Saved \(name)")
    }

    private func updateCurrentScene() {
        guard viewModel.updateCurrentScene(context: modelContext) else {
            presentSaveScene()
            return
        }
        confirmSave("Updated \(viewModel.currentTitle)")
    }

    private func confirmSave(_ announcement: String) {
        saveFeedbackCount += 1
        AccessibilityNotification.Announcement(announcement).post()
    }

    // MARK: - Scene Anchoring

    /// The dock skips from anywhere. With the mix scrolled away, the grid is
    /// what must hold still; at the top it's the mix, which does by itself.
    private func holdScenesIfReading() {
        if scroll.depth >= 1 { sceneListAnchor.armForSceneSwap() }
    }

    /// The scenes sit under the mix, whose height follows the layer count.
    /// Left alone, loading a scene with more (or fewer) layers slid the
    /// tapped poster out from under the finger. Right after a scene tap,
    /// scroll by the same amount, on the same curve, so the grid holds still
    /// and the mix above moves instead.
    private func keepScenesInPlace(mixGrewBy delta: CGFloat) {
        guard let target = sceneListAnchor.scrollTarget(forGrowth: delta) else { return }
        if reduceMotion {
            scrollPosition.scrollTo(y: target)
        } else {
            withAnimation(HushMotion.sceneSwap) {
                scrollPosition.scrollTo(y: target)
            }
        }
    }
}

/// What floats over the mix's scroll view: the dock below, warnings above.
/// Also reports the scroll, so the sea can dim under the content.
private struct MixPaneChrome<Bottom: View, Banner: View>: ViewModifier {
    let scroll: PlayerScroll
    @ViewBuilder let bottom: Bottom
    @ViewBuilder let banner: Banner

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                scroll.update(offset: offset)
            }
            // Folding or resizing swaps in a new scroll view at the top. It
            // doesn't report where it starts, so the old depth would stay.
            .onAppear { scroll.update(offset: 0) }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .safeAreaInset(edge: .top, spacing: 0) { banner }
    }
}

private struct PlayerHaptics: ViewModifier {
    let viewModel: PlayerViewModel
    let saveFeedbackCount: Int

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: PlayerMoment(viewModel)) { $1.feedback(after: $0) }
            .sensoryFeedback(.success, trigger: saveFeedbackCount)
    }
}

/// Everything on the player you can feel change. One value and one answer,
/// so an action that changes several of them is still a single tap.
nonisolated struct PlayerMoment: Equatable {
    var isPlaying = false
    var layerCount = 0
    var mixGeneration = 0
    var timerEnd: Date?

    @MainActor init(_ viewModel: PlayerViewModel) {
        isPlaying = viewModel.isPlaying
        layerCount = viewModel.activeSources.count
        mixGeneration = viewModel.mixGeneration
        timerEnd = viewModel.timerState.endDate
    }

    init() {}

    func feedback(after old: PlayerMoment) -> SensoryFeedback? {
        // Whatever starts a timer has its own tap, also when that starts a
        // paused mix.
        if timerEnd != nil, timerEnd != old.timerEnd { return nil }
        if mixGeneration != old.mixGeneration || isPlaying != old.isPlaying { return .selection }
        return layerCount != old.layerCount ? .impact(weight: .light) : nil
    }
}

/// A scene the user just hid, kept while its Undo toast is on screen.
private struct HiddenSceneUndo: Identifiable {
    let id = UUID()
    let preset: Preset
    /// The hidden scene was the loaded one, so Undo restores the header too.
    let wasLoaded: Bool
}
#endif
