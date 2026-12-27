import AppIntents

// Shortcuts and Siri actions that only the app needs: start a timer, stop.
// They run in the app process, like `PlaySceneIntent`.

struct StartTimerIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Start Timer"
    static let description = IntentDescription("Plays your last mix and stops it when the time is up.")
    /// The range the app's own timer offers.
    static let minutes = 1...180

    @Parameter(title: "Minutes", inclusiveRange: (1, 180), requestValueDialog: "How many minutes?")
    var minutes: Int

    @Dependency private var player: PlayerViewModel

    static var parameterSummary: some ParameterSummary {
        Summary("Start a \(\.$minutes) minute timer")
    }

    init() {}

    init(minutes: Int) {
        self.minutes = minutes
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await player.startTimerRemotely(minutes: minutes)
        return .result()
    }
}

#if os(iOS)
/// Asks the system to allow the timer's Live Activity from the background.
/// When it still refuses, the activity starts the next time Hush is opened.
extension StartTimerIntent: LiveActivityIntent {}
#endif

struct StopPlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Stop"
    static let description = IntentDescription("Stops the sound and any running timer.")

    @Dependency private var player: PlayerViewModel

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await player.stopRemotely()
        return .result()
    }
}

nonisolated enum PlaybackIntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case nothingToPlay

    var localizedStringResource: LocalizedStringResource {
        "There's no scene to play. Open Hush and pick one."
    }
}

// MARK: - The player's side

extension PlayerViewModel {
    /// Hands the player to every intent. Call once, at launch.
    func registerForIntents() {
        AppDependencyManager.shared.add(dependency: self)
        let remote = PlaybackRemote(
            togglePlayback: { [weak self] in try await self?.togglePlaybackRemotely() },
            cancelTimer: { [weak self] in await self?.cancelTimerRemotely() }
        )
        AppDependencyManager.shared.add(dependency: remote)
    }

    /// Makes sure there's a mix to play: the one on screen, else the last
    /// session's (the system may have just launched Hush), else the first
    /// scene in the list. Internal for tests.
    func loadLastMixIfNeeded() -> Bool {
        guard activeSources.isEmpty else { return true }
        if restoreLastSession() { return true }
        guard let first = resolvedScenes().first else { return false }
        replaceActiveSources(with: first.sources, preset: first, animated: false)
        return !activeSources.isEmpty
    }

    func togglePlaybackRemotely() async throws {
        if isPlaying {
            stop()
        } else {
            guard loadLastMixIfNeeded() else { throw PlaybackIntentError.nothingToPlay }
            AudioEngine.shared.configureAudioSession()
            play()
            // A background launch never sees a scene-phase change.
            saveLastSession()
        }
        await TimerActivityController.shared.settle()
    }

    func startTimerRemotely(minutes: Int) async throws {
        guard loadLastMixIfNeeded() else { throw PlaybackIntentError.nothingToPlay }
        AudioEngine.shared.configureAudioSession()
        let range = StartTimerIntent.minutes
        let clamped = min(range.upperBound, max(range.lowerBound, minutes))
        startTimer(duration: TimeInterval(clamped) * 60)
        saveLastSession()
        await TimerActivityController.shared.settle()
    }

    func cancelTimerRemotely() async {
        stopTimer()
        await TimerActivityController.shared.settle()
    }

    func stopRemotely() async {
        stop()
        stopTimer()
        await TimerActivityController.shared.settle()
    }
}
