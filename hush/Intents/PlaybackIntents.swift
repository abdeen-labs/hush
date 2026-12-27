import AppIntents

// The two intents behind buttons outside the app: the Control Center control
// and the Live Activity. Compiled into the widget extension, which shows the
// buttons, and into the app, whose process the system runs them in.

/// What the system's buttons and shortcuts can ask of the player. The widget
/// extension can name this type without compiling the player; only the app
/// ever makes one.
final class PlaybackRemote {
    let togglePlayback: () async throws -> Void
    let cancelTimer: () async -> Void

    init(togglePlayback: @escaping () async throws -> Void, cancelTimer: @escaping () async -> Void) {
        self.togglePlayback = togglePlayback
        self.cancelTimer = cancelTimer
    }
}

/// An `AudioPlaybackIntent` runs in the app's process, launched in the
/// background when it has to be, and may start audio there.
struct PlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Plays your last mix, or pauses it.")

    @Dependency private var remote: PlaybackRemote

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        try await remote.togglePlayback()
        return .result()
    }
}

#if os(iOS)
/// The Live Activity's cancel button. The sound keeps playing, as it does
/// when the timer is canceled in the app.
struct CancelTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Cancel Timer"
    static let isDiscoverable = false

    @Dependency private var remote: PlaybackRemote

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await remote.cancelTimer()
        return .result()
    }
}
#endif
