#if os(iOS)
import Accessibility
import SwiftUI
import SwiftData
import AVFoundation

struct SettingsView: View {
    let viewModel: PlayerViewModel

    @AppStorage("autoResumeLast") private var autoResumeLast = false
    @AppStorage("mixWithOtherAudio") private var mixWithOtherAudio = true
    @AppStorage("fadeDuration") private var fadeDuration: Double = AudioConstants.defaultFadeDuration
    @AppStorage("binauralCarrier") private var binauralCarrier: Double = Double(AudioConstants.defaultBinauralCarrier)
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("appearance") private var appearanceRaw: String = Appearance.system.rawValue
    @AppStorage(PrefsKey.hiddenBuiltInPresets) private var hiddenBuiltInData = Data()
    @AppStorage(PrefsKey.renamedBuiltInPresets) private var renamedBuiltInData = Data()
    @AppStorage(PrefsKey.sceneOrder) private var sceneOrderData = Data()

    @State private var headphonesConnected = AudioEngine.headphonesConnected
    @State private var showCredits = false
    @State private var showResetConfirmation = false
    @State private var isResetting = false
    @State private var hiddenScenesRestored = false
    @State private var sceneNamesReset = false
    @State private var sceneOrderReset = false
    /// The large title has scrolled away, so the bar says it.
    @State private var isTitleInBar = false

    private var hiddenSceneCount: Int {
        BuiltInSceneStore.decodeHidden(hiddenBuiltInData).count
    }

    private var renamedSceneCount: Int {
        BuiltInSceneStore.decodeRenamed(renamedBuiltInData).count
    }

    private var hasCustomSceneOrder: Bool {
        SceneOrderStore.hasCustomOrder(sceneOrderData)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(UserSoundLibrary.self) private var userSoundLibrary
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mood: SeascapeMood {
        SeascapeState.mood(for: viewModel.activeSources)
    }

    private var palette: SeascapePalette { viewModel.palette(for: colorScheme) }

    /// Sky and first waves; the settings sit in the deep water below, as in
    /// the timer sheet.
    private static let skyHeight: CGFloat = 200
    /// More sky above, for pulling down past the top.
    private static let spareSky: CGFloat = 420

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Text("Settings")
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .foregroundStyle(HushPalette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        // The moon keeps the trailing side.
                        .padding(.trailing, 96)
                        .frame(minHeight: Self.skyHeight - 56, alignment: .topLeading)

                    appearanceSection
                    soundSection
                    tonesSection
                    librarySection
                    aboutSection
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
                .background(alignment: .top) { sea }
            }
            .background(palette.waves[3].color.ignoresSafeArea())
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.contentInsets.top > 52
            } action: { _, isPast in
                withAnimation(reduceMotion ? nil : HushMotion.standard) { isTitleInBar = isPast }
            }
            .overlay {
                if isResetting { resetOverlay }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
                headphonesConnected = viewModel.headphonesConnected
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(isTitleInBar ? .automatic : .hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Settings")
                        .font(.headline)
                        .foregroundStyle(HushPalette.textPrimary)
                        .opacity(isTitleInBar ? 1 : 0)
                        .accessibilityHidden(true)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(HushPalette.textPrimary)
                }
            }
            .sheet(isPresented: $showCredits) {
                CreditsView()
                    .environment(\.seascapeMood, mood)
            }
            .alert("Reset Hush?", isPresented: $showResetConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    resetApp()
                }
            } message: {
                Text("This will delete all saved scenes, imported sounds, and preferences. You'll start from onboarding.")
            }
        }
        .tint(HushPalette.accentSoft)
        .environment(\.seascapeMood, mood)
    }

    // MARK: - Sea

    private var sea: some View {
        let height = Self.skyHeight + Self.spareSky
        var state = SeascapeState(sources: viewModel.activeSources, isDark: colorScheme == .dark)
        // Up while the mix plays, on the water when it's paused.
        state.altitude = viewModel.isPlaying ? 0.62 : 0
        state.moonX = 0.8
        state.horizon = Double((height - 62) / height)
        state.moonRadius = 0.13
        return SeascapeView(state: state, isAnimating: viewModel.isPlaying)
            .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: state)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [palette.waves[3].color.opacity(0), palette.waves[3].color],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 60)
            }
            .frame(height: height)
            .offset(y: -Self.spareSky)
    }

    // MARK: - Sections

    /// A titled group. Its rows bring their own surfaces.
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MoodSectionHeader(title)
                .padding(.leading, 4)
            content()
        }
    }

    private var appearanceSection: some View {
        section("Appearance") {
            // Pictures side by side, or rows once the words need the width.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                ForEach([Appearance.light, .dark, .system]) { option in
                    AppearanceCard(
                        appearance: option, mood: mood,
                        isSelected: (Appearance(rawValue: appearanceRaw) ?? .system) == option
                    ) {
                        appearanceRaw = option.rawValue
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: appearanceRaw)
        }
    }

    private var soundSection: some View {
        section("Sound") {
            VStack(spacing: 0) {
                Toggle(isOn: Binding(
                    get: { viewModel.isDriftEnabled },
                    set: { viewModel.isDriftEnabled = $0 }
                )) {
                    SettingsLabel("Drift", icon: "water.waves",
                                  detail: "Each sound's level slowly rises and falls on its own.")
                }
                .settingsRow()

                SettingsDivider()

                Toggle(isOn: $mixWithOtherAudio) {
                    SettingsLabel("Mix with other audio", icon: "music.note.list",
                                  detail: mixWithOtherAudio
                                      ? "Plays alongside music and podcasts. Turn off for playback controls on the lock screen."
                                      : "Has playback controls on the lock screen, and pauses other audio.")
                }
                .onChange(of: mixWithOtherAudio) { _, newValue in
                    viewModel.setMixWithOtherAudio(newValue)
                }
                .settingsRow()

                SettingsDivider()

                Toggle(isOn: $autoResumeLast) {
                    SettingsLabel("Resume on open", icon: "arrow.counterclockwise",
                                  detail: "Plays your last mix when Hush opens.")
                }
                .settingsRow()
            }
            .moodPanel(radius: HushRadius.lg)

            SettingsFader(
                title: "Fade in and out", icon: "circle.lefthalf.filled",
                value: $fadeDuration, range: 0.1...2, step: 0.1, tint: palette.faderTint,
                shown: "\(String(format: "%.1f", fadeDuration)) s",
                spoken: "\(String(format: "%.1f", fadeDuration)) seconds"
            )
        }
    }

    private var tonesSection: some View {
        section("Beats") {
            SettingsFader(
                title: "Carrier frequency", icon: "tuningfork",
                value: $binauralCarrier, range: 100...500, step: 10, tint: palette.faderTint,
                shown: "\(Int(binauralCarrier)) Hz", spoken: "\(Int(binauralCarrier)) hertz"
            )
            .onChange(of: binauralCarrier) { _, newValue in
                viewModel.setBinauralCarrier(Float(newValue))
            }

            Label(headphonesConnected ? "Headphones connected" : "Binaural beats need headphones",
                  systemImage: headphonesConnected ? "checkmark.circle" : "headphones")
                .font(.footnote)
                .foregroundStyle(HushPalette.textSecondary)
                .padding(.leading, 4)
        }
    }

    private var librarySection: some View {
        section("Library") {
            VStack(spacing: 0) {
                NavigationLink {
                    UserSoundManagementView(viewModel: viewModel)
                } label: {
                    HStack {
                        SettingsLabel("Imported Sounds", icon: "square.and.arrow.down", detail: importsDetail)
                        Spacer(minLength: 8)
                        SettingsChevron()
                    }
                    .settingsRow()
                }
                .buttonStyle(HushPressButtonStyle())

                // Two separate restores: bringing hidden scenes back must not
                // also wipe every rename. Each is here only while there's
                // something to restore, then stays to say it's done.
                if hiddenSceneCount > 0 || hiddenScenesRestored {
                    restoreRow("Show Hidden Scenes", done: "Hidden scenes are back", icon: "eye",
                               detail: hiddenSceneCount == 1 ? "1 scene" : "\(hiddenSceneCount) scenes",
                               isDone: hiddenScenesRestored && hiddenSceneCount == 0) {
                        hiddenBuiltInData = Data()
                        withAnimation(HushMotion.quick) { hiddenScenesRestored = true }
                        AccessibilityNotification.Announcement("Hidden scenes are back").post()
                    }
                }
                if renamedSceneCount > 0 || sceneNamesReset {
                    restoreRow("Reset Scene Names", done: "Scenes have their original names",
                               icon: "character.cursor.ibeam", detail: "Only for the scenes that came with Hush",
                               isDone: sceneNamesReset && renamedSceneCount == 0, action: resetSceneNames)
                }
                if hasCustomSceneOrder || sceneOrderReset {
                    restoreRow("Reset Scene Order", done: "Scenes are in their original order",
                               icon: "arrow.up.arrow.down", detail: "Undoes the order you dragged them into",
                               isDone: sceneOrderReset && !hasCustomSceneOrder, action: resetSceneOrder)
                }
            }
            .moodPanel(radius: HushRadius.lg)
        }
    }

    private var importsDetail: String {
        let count = userSoundLibrary.assetsByID.count
        guard count > 0 else { return "Use your own audio files" }
        let size = String(format: "%.1f MB", Double(userSoundLibrary.totalDiskUsage) / 1_000_000)
        return "\(count) \(count == 1 ? "sound" : "sounds"), \(size)"
    }

    @ViewBuilder private func restoreRow(
        _ title: String, done: String, icon: String, detail: String,
        isDone: Bool, action: @escaping () -> Void
    ) -> some View {
        SettingsDivider()
        Button(action: action) {
            SettingsLabel(isDone ? done : title, icon: isDone ? "checkmark" : icon, detail: isDone ? nil : detail)
                .contentTransition(.opacity)
                .settingsRow()
        }
        .buttonStyle(HushPressButtonStyle())
        .disabled(isDone)
    }

    private var aboutSection: some View {
        section("About") {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hush \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.headline)
                        .foregroundStyle(HushPalette.textPrimary)
                    Text("Free and open source, under the GPL v3. No accounts, no analytics, no tracking.")
                    Text("Hush is for listening. It makes no health claims.")
                    Text("\(Int(viewModel.actualSampleRate)) Hz, 32-bit float")
                        .monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(HushPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .settingsRow()

                SettingsDivider()

                Button {
                    showCredits = true
                } label: {
                    HStack {
                        SettingsLabel("Credits and Licenses", icon: "heart")
                        Spacer(minLength: 8)
                        SettingsChevron()
                    }
                    .settingsRow()
                }
                .buttonStyle(HushPressButtonStyle())
            }
            .moodPanel(radius: HushRadius.lg)

            VStack(spacing: 8) {
                Button(role: .destructive) {
                    showResetConfirmation = true
                } label: {
                    Text("Reset Hush")
                        .font(.headline)
                        .foregroundStyle(HushPalette.danger)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .overlay(Capsule().strokeBorder(HushPalette.danger.opacity(0.5), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(HushPressButtonStyle())
                .disabled(isResetting)

                Text("Deletes your scenes, imported sounds and preferences.")
                    .font(.footnote)
                    .foregroundStyle(HushPalette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 18)
        }
    }

    private var resetOverlay: some View {
        ZStack {
            HushPalette.scrim
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(HushPalette.accent)
                    .controlSize(.large)

                Text("Resetting Hush…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .hushPanel(radius: HushRadius.md)
        }
        .transition(.opacity)
    }

    private func resetSceneNames() {
        let renamedIDs = BuiltInSceneStore.decodeRenamed(renamedBuiltInData).keys
        renamedBuiltInData = Data()
        // A reset is a rename: the loaded scene's header and Now Playing take
        // the original name back. Skip built-ins whose edited saved version
        // owns the slot — that version keeps its own name.
        let shadowed = Set(((try? modelContext.fetch(FetchDescriptor<SavedPreset>())) ?? []).map(\.stableID))
        for id in renamedIDs where !shadowed.contains(id) {
            if let original = Preset.builtIn.first(where: { $0.id == id }) {
                viewModel.handlePresetRenamed(id: id, newName: original.name)
            }
        }
        withAnimation(HushMotion.quick) { sceneNamesReset = true }
        AccessibilityNotification.Announcement("Scene names reset").post()
    }

    /// Back to built-ins first, then your scenes newest first. Remote
    /// next/previous follows, since it reads the same stored order.
    private func resetSceneOrder() {
        SceneOrderStore.reset()
        withAnimation(HushMotion.quick) { sceneOrderReset = true }
        AccessibilityNotification.Announcement("Scene order reset").post()
    }

    /// Clears all in-memory playback state, so ContentView sees a clean view
    /// model when it re-renders into onboarding. Drift lives there too: wiping
    /// the stored preference alone would leave it running until relaunch.
    static func resetPlayer(_ viewModel: PlayerViewModel) {
        viewModel.clearSession()
        viewModel.isDriftEnabled = false
    }

    private func resetApp() {
        withAnimation(HushMotion.standard) {
            isResetting = true
        }

        Self.resetPlayer(viewModel)

        // Delete all saved presets
        let presetDescriptor = FetchDescriptor<SavedPreset>()
        if let savedPresets = try? modelContext.fetch(presetDescriptor) {
            for preset in savedPresets { modelContext.delete(preset) }
        }
        try? modelContext.save()

        // Imported sounds go through the library, which owns its own
        // ModelContext and cached snapshot — deleting the records on this
        // view's context would leave the library resolving dead assets.
        userSoundLibrary.resetAll()

        // Sweep stray files the records didn't know about (crashed
        // half-imports), then recreate the empty directory so a later
        // import in this same process doesn't fail its copy.
        let userSoundsDir = UserSoundLibrary.defaultStorageDirectory()
        try? FileManager.default.removeItem(at: userSoundsDir)
        try? FileManager.default.createDirectory(at: userSoundsDir, withIntermediateDirectories: true)

        // Nuke all UserDefaults for the app
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        // removePersistentDomain doesn't clear @AppStorage's cached value for
        // this process; write explicitly so ContentView sees the change.
        hasCompletedOnboarding = false

        // Brief pause so the overlay is perceivable, then dismiss the sheet.
        // ContentView observes `hasCompletedOnboarding` and will render the
        // onboarding flow automatically — no `exit(0)` (Apple HIG: never
        // quit programmatically).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            dismiss()
        }
    }
}

// MARK: - Pieces

/// One theme as a picture of itself: the current mix's sea by day, by night,
/// or half of each.
private struct AppearanceCard: View {
    let appearance: Appearance
    let mood: SeascapeMood
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: HushRadius.md, style: .continuous) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                picture
                    .frame(maxWidth: .infinity)
                    .frame(height: 96)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(HushPalette.outlineStrong, lineWidth: 1))
                    .padding(4)
                    .overlay {
                        RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous)
                            .strokeBorder(HushPalette.textPrimary, lineWidth: 2)
                            .opacity(isSelected ? 1 : 0)
                    }
                HStack(spacing: 5) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                    }
                    Text(appearance.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? HushPalette.textPrimary : HushPalette.textSecondary)
            }
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : HushMotion.standard, value: isSelected)
        }
        .buttonStyle(HushPressButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appearance.label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var picture: some View {
        switch appearance {
        case .light: sea(isDark: false)
        case .dark: sea(isDark: true)
        case .system:
            sea(isDark: false).overlay {
                sea(isDark: true).mask {
                    GeometryReader { proxy in
                        Path { path in
                            path.move(to: CGPoint(x: proxy.size.width * 0.62, y: 0))
                            path.addLine(to: CGPoint(x: proxy.size.width, y: 0))
                            path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height))
                            path.addLine(to: CGPoint(x: proxy.size.width * 0.38, y: proxy.size.height))
                        }
                    }
                }
            }
        }
    }

    private func sea(isDark: Bool) -> some View {
        var state = SeascapeState(sources: [], isDark: isDark)
        state.palette = .palette(for: mood, isDark: isDark)
        state.altitude = 0.5
        state.moonX = 0.5
        state.horizon = 0.56
        state.moonRadius = 0.2
        return SeascapeView(state: state, isAnimating: false, phase: 14)
    }
}

/// A setting on a scale, set the way levels are.
struct SettingsFader: View {
    let title: String
    let icon: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let tint: Color
    let shown: String
    let spoken: String

    private var span: Double { range.upperBound - range.lowerBound }

    var body: some View {
        LevelFader(
            title: title, icon: icon,
            level: Binding(
                get: { Float((value - range.lowerBound) / span) },
                set: { value = Self.value(at: $0, in: range, step: step) }
            ),
            tint: tint, value: (shown, spoken), step: Float(step / span)
        )
    }

    /// The nearest step to a fader's position.
    nonisolated static func value(at level: Float, in range: ClosedRange<Double>, step: Double) -> Double {
        let raw = range.lowerBound + Double(level) * (range.upperBound - range.lowerBound)
        return min(range.upperBound, max(range.lowerBound, (raw / step).rounded() * step))
    }
}

private struct SettingsLabel: View {
    let title: String
    let icon: String
    var detail: String?

    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 26
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, icon: String, detail: String? = nil) {
        self.title = title
        self.icon = icon
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 12) {
            // The words need the width more at accessibility sizes.
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.medium))
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(HushPalette.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(HushPalette.textPrimary)
    }
}

private struct SettingsChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(HushPalette.textSecondary)
            .accessibilityHidden(true)
    }
}

private struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(HushPalette.outline)
            .frame(height: 1)
            .padding(.leading, 18)
            .accessibilityHidden(true)
    }
}

private extension View {
    func settingsRow() -> some View {
        padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
    }
}
#endif
