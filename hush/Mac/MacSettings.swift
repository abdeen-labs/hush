#if os(macOS)
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct MacSettingsView: View {
    let model: MacModel

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { MacGeneralSettings(model: model) }
            Tab("Sound", systemImage: "slider.horizontal.3") { MacSoundSettings(model: model) }
            Tab("Imported Sounds", systemImage: "music.note.list") { MacImportSettings(model: model) }
            Tab("Advanced", systemImage: "arrow.counterclockwise") { MacAdvancedSettings(model: model) }
            Tab("About", systemImage: "info.circle") { MacAboutSettings() }
        }
        .frame(width: 500)
    }
}

struct MacGeneralSettings: View {
    let model: MacModel

    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("autoResumeLast") private var autoResumeLast = false
    @AppStorage(MacPrefs.showsMenuBarExtra) private var showsMenuBarExtra = true
    @AppStorage("mixWithOtherAudio") private var mixWithOtherAudio = AudioEngine.mixWithOtherAudioDefault
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: appearance) { model.applyAppearance() }
            }

            Section {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                if let loginError {
                    Text(loginError)
                        .font(.caption)
                        .foregroundStyle(HushPalette.danger)
                }
                Toggle("Play the last mix when Hush opens", isOn: $autoResumeLast)
                Toggle("Show Hush in the menu bar", isOn: $showsMenuBarExtra)
            }

            Section {
                Toggle("Use media keys and Now Playing", isOn: Binding(
                    get: { !mixWithOtherAudio },
                    set: { model.player.setMixWithOtherAudio(!$0) }
                ))
            } footer: {
                Text("When off, the play and pause keys stay with your music app. Hush plays alongside other apps either way.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { opensAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        loginError = nil
        do {
            if isOn {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    loginError = "Allow Hush in System Settings \u{2192} General \u{2192} Login Items."
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct MacSoundSettings: View {
    let model: MacModel

    @AppStorage("fadeDuration") private var fadeDuration = AudioConstants.defaultFadeDuration
    @AppStorage("binauralCarrier") private var binauralCarrier = Double(AudioConstants.defaultBinauralCarrier)
    @State private var headphonesConnected = AudioEngine.headphonesConnected

    var body: some View {
        Form {
            Section {
                LabeledContent("Fade in and out") {
                    HStack {
                        Slider(value: $fadeDuration, in: 0.1...2)
                            .accessibilityLabel("Fade length")
                            .accessibilityValue("\(fadeDuration, specifier: "%.1f") seconds")
                        Text("\(fadeDuration, specifier: "%.1f") s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                Toggle(isOn: Binding(get: { model.player.isDriftEnabled }, set: { model.player.isDriftEnabled = $0 })) {
                    Text("Drift")
                    Text("Each level wanders slowly on its own.")
                }
            }

            Section("Binaural Beats") {
                LabeledContent("Carrier tone") {
                    HStack {
                        Slider(value: $binauralCarrier, in: 100...500)
                            .accessibilityLabel("Carrier tone")
                            .accessibilityValue("\(Int(binauralCarrier)) hertz")
                            .onChange(of: binauralCarrier) { _, value in
                                model.player.setBinauralCarrier(Float(value.rounded()))
                            }
                        Text("\(Int(binauralCarrier)) Hz")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                LabeledContent("Headphones", value: headphonesConnected ? "Connected" : "Not connected")
            }

            Section {
                LabeledContent("Output", value: "\(Int(model.player.actualSampleRate)) Hz, 32-bit float")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: AudioOutputMonitor.didChange)) { _ in
            headphonesConnected = AudioEngine.headphonesConnected
        }
    }
}

struct MacImportSettings: View {
    let model: MacModel

    @Environment(UserSoundLibrary.self) private var library
    @State private var editing: UserSoundAsset?
    @State private var deleting: UserSoundAsset?
    @State private var relinkTarget: UserSoundAsset?
    @State private var isRelinking = false
    @State private var relinkError: String?

    var body: some View {
        VStack(spacing: 0) {
            if library.assetsByID.isEmpty {
                ContentUnavailableView(
                    "No Imported Sounds", systemImage: "music.note.list",
                    description: Text("Drag audio files onto the Hush window to add your own.")
                )
                .frame(maxHeight: .infinity)
            } else {
                List(library.sortedAssets) { asset in
                    row(asset)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            Divider()
            HStack {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(library.totalDiskUsage > 200_000_000 ? AnyShapeStyle(HushPalette.danger) : AnyShapeStyle(.secondary))
                Spacer()
                Button("Import\u{2026}") { model.chooseFilesToImport() }
            }
            .padding(12)
        }
        .frame(height: 360)
        .fileImporter(isPresented: $isRelinking, allowedContentTypes: [.audio]) { [relinkTarget] result in
            guard let relinkTarget else { return }
            model.filesPicked(result.map { [$0] }, for: .relink(relinkTarget))
            // Said here, not in the main window, which may be closed.
            relinkError = model.fileError
            model.fileError = nil
        }
        .alert("Couldn't Use That File", isPresented: Binding(
            get: { relinkError != nil }, set: { if !$0 { relinkError = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(relinkError ?? "")
        }
        .sheet(item: $editing) { asset in
            ImportSoundSheet(mode: .edit(asset: asset), library: library)
                .frame(width: 460, height: 560)
        }
        .confirmationDialog(
            "Delete \u{201C}\(deleting?.displayName ?? "")\u{201D}?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { asset in
            Button("Delete", role: .destructive) { model.deleteImport(asset) }
        } message: { _ in
            Text("Scenes that use this sound will skip it.")
        }
    }

    private var summary: String {
        let count = library.assetsByID.count
        guard count > 0 else { return "Imported sounds stay on this Mac." }
        let size = library.totalDiskUsage.formatted(.byteCount(style: .file))
        return "\(count) sound\(count == 1 ? "" : "s"), \(size)"
    }

    private func row(_ asset: UserSoundAsset) -> some View {
        HStack(spacing: 10) {
            Image(systemName: asset.isMissing ? "exclamationmark.triangle.fill" : (asset.iconOverride ?? asset.category.icon))
                .foregroundStyle(asset.isMissing ? HushPalette.danger : HushPalette.textSecondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(asset.displayName)
                    .lineLimit(1)
                Text(asset.isMissing ? "File missing" : detail(asset))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if asset.isMissing {
                Button("Relink\u{2026}") { relink(asset) }
            }
            Menu {
                Button("Edit\u{2026}") { editing = asset }
                Button("Relink File\u{2026}") { relink(asset) }
                Divider()
                Button("Delete\u{2026}", role: .destructive) { deleting = asset }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for \(asset.displayName)")
        }
        .padding(.vertical, 3)
    }

    private func detail(_ asset: UserSoundAsset) -> String {
        let length = Duration.seconds(asset.durationSeconds).formatted(.time(pattern: .minuteSecond))
        return "\(asset.category.rawValue), \(length), \(asset.fileSizeBytes.formatted(.byteCount(style: .file)))"
    }

    private func relink(_ asset: UserSoundAsset) {
        relinkTarget = asset
        isRelinking = true
    }
}

struct MacAdvancedSettings: View {
    let model: MacModel
    @State private var isConfirmingReset = false

    var body: some View {
        let scenes = model.scenes
        Form {
            Section("Scenes") {
                action("Hidden scenes", detail: scenes.hidden.isEmpty ? "None" : "\(scenes.hidden.count)",
                       button: "Show All", isEnabled: !scenes.hidden.isEmpty) { scenes.showAll() }
                action("Built-in scene names", detail: scenes.hasRenamedBuiltIns ? "Changed" : "Original",
                       button: "Reset", isEnabled: scenes.hasRenamedBuiltIns) { model.resetSceneNames() }
                action("Scene order", detail: scenes.hasCustomOrder ? "Custom" : "Original",
                       button: "Reset", isEnabled: scenes.hasCustomOrder) { scenes.resetOrder() }
            }
            Section {
                LabeledContent {
                    Button("Reset Hush\u{2026}", role: .destructive) { isConfirmingReset = true }
                } label: {
                    Text("Start over")
                    Text("Deletes your scenes, imported sounds and settings.")
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Reset Hush?", isPresented: $isConfirmingReset) {
            Button("Reset", role: .destructive) { model.resetEverything() }
        } message: {
            Text("Your scenes, imported sounds and settings will be deleted. This can't be undone.")
        }
    }

    private func action(_ title: String, detail: String, button: String, isEnabled: Bool,
                        perform: @escaping () -> Void) -> some View {
        LabeledContent {
            Text(detail)
                .foregroundStyle(.secondary)
            Button(button, action: perform)
                .disabled(!isEnabled)
                .accessibilityLabel("\(button) \(title.lowercased())")
        } label: {
            Text(title)
        }
    }
}

struct MacAboutSettings: View {
    @State private var showsCredits = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Hush \(version)")
                    .font(.title3.weight(.semibold))
                Text("Free and open source under the GPL v3. No accounts, no analytics, no tracking.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Credits and Licenses\u{2026}") { showsCredits = true }
                Link("Source Code", destination: URL(string: "https://github.com/abdeen-labs/hush")!)
                    .buttonStyle(.bordered)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showsCredits) {
            CreditsView()
                .frame(width: 440, height: 500)
        }
    }
}
#endif
