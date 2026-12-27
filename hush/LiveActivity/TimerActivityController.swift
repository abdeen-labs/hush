import Foundation

#if os(iOS)
import ActivityKit
import UIKit
import os.log

private let activityLogger = Logger(subsystem: "dev.abdeen.hush", category: "TimerActivity")

/// Mirrors the running timer to a Live Activity.
///
/// It watches the player instead of being called by it: any path that starts,
/// pauses, restarts or ends a timer is covered without knowing this exists.
/// The countdown itself is the system's; updates go out only when something
/// else on the activity would look different.
final class TimerActivityController {
    static let shared = TimerActivityController(client: SystemTimerActivityClient())

    private let client: any TimerActivityClient
    private weak var player: PlayerViewModel?
    private var foregroundObserver: (any NSObjectProtocol)?
    private var terminationObserver: (any NSObjectProtocol)?
    /// Runs one sync after another, so an older state can't land last.
    private var queue: Task<Void, Never>?

    private var activityID: String?
    private var shown: TimerActivityState?
    /// The timer this controller has already answered for, by its end date.
    /// A timer gets one activity: swiping it away shouldn't bring it back.
    private var handledEnd: Date?
    /// The system refused to start one (Hush wasn't in front, or activities
    /// are off). Worth another try when the app comes forward.
    private var wasRefused = false

    init(client: any TimerActivityClient) {
        self.client = client
    }

    /// Starts mirroring `player`, and clears out activities an earlier run
    /// left behind. Call once, at launch.
    func follow(_ player: PlayerViewModel) {
        self.player = player
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryAfterRefusal() }
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.client.endAllNow() }
        }

        let leftovers = client.runningIDs
        let adopted = player.timerActivityState == nil ? nil : leftovers.first
        activityID = adopted
        for id in leftovers where id != adopted {
            enqueue { [client] in await client.end(id) }
        }
        observe()
        sync()
    }

    /// Waits until the activity shows the player's current state. Intents call
    /// this before returning, while the app is sure to be running.
    func settle() async {
        await sync().value
    }

    func retryAfterRefusal() {
        guard wasRefused else { return }
        wasRefused = false
        handledEnd = nil
        sync()
    }

    private func observe() {
        withObservationTracking {
            _ = player?.timerActivityState
        } onChange: { [weak self] in
            // Fires before the change lands; read it on the next turn.
            Task { @MainActor [weak self] in
                self?.observe()
                self?.sync()
            }
        }
    }

    @discardableResult
    private func sync() -> Task<Void, Never> {
        enqueue { [weak self] in await self?.apply() }
    }

    @discardableResult
    private func enqueue(_ work: @escaping () async -> Void) -> Task<Void, Never> {
        let previous = queue
        let task = Task {
            await previous?.value
            await work()
        }
        queue = task
        return task
    }

    private func apply() async {
        guard let state = player?.timerActivityState else {
            let id = activityID
            activityID = nil
            shown = nil
            handledEnd = nil
            wasRefused = false
            if let id { await client.end(id) }
            return
        }

        // Swiped away, or ended by the system.
        if let id = activityID, !client.runningIDs.contains(id) {
            activityID = nil
            shown = nil
        }

        if let id = activityID {
            handledEnd = state.end
            guard state != shown else { return }
            shown = state
            await client.update(id, to: state)
        } else if handledEnd != state.end {
            handledEnd = state.end
            do {
                activityID = try client.start(state)
                shown = state
            } catch {
                wasRefused = true
                activityLogger.info("Live Activity not started: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

// MARK: - What the activity shows

extension PlayerViewModel {
    /// How many positions the moon takes on its way down. Each one is an
    /// update, so few enough to be cheap and enough to see it move.
    private static let moonSteps = 30.0

    /// The running timer as a Live Activity state; nil without one.
    var timerActivityState: TimerActivityState? {
        guard let end = timerState.endDate, timerState.isRunning else { return nil }
        let duration = max(1, timerState.selectedDuration)
        // Short timers take fewer steps, so updates stay 10 s apart.
        let steps = min(Self.moonSteps, max(1, (duration / 10).rounded()))
        let remaining = isPlaying ? ((1 - timerState.progress) * steps).rounded(.up) / steps : 0
        return TimerActivityState(
            sceneName: activeSources.isEmpty ? "Timer" : currentTitle,
            mood: SeascapeState.mood(for: activeSources),
            start: end.addingTimeInterval(-duration),
            end: end,
            isPlaying: isPlaying,
            // An even descent: the sketch's moon goes under at exactly -1.
            altitude: isPlaying ? remaining * 2 - 1 : 0
        )
    }
}

// MARK: - ActivityKit

/// The slice of ActivityKit the controller uses, so tests can stand in for it.
protocol TimerActivityClient {
    var runningIDs: [String] { get }
    func start(_ state: TimerActivityState) throws -> String
    func update(_ id: String, to state: TimerActivityState) async
    func end(_ id: String) async
    /// Blocks until done: the process is about to go away.
    func endAllNow()
}

private struct SystemTimerActivityClient: TimerActivityClient {
    enum Refusal: Error { case activitiesDisabled }

    typealias TimerActivity = Activity<TimerActivityAttributes>

    var runningIDs: [String] {
        TimerActivity.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map(\.id)
    }

    func start(_ state: TimerActivityState) throws -> String {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw Refusal.activitiesDisabled }
        return try TimerActivity.request(
            attributes: TimerActivityAttributes(), content: content(state), pushType: nil
        ).id
    }

    func update(_ id: String, to state: TimerActivityState) async {
        await activity(id)?.update(content(state))
    }

    func end(_ id: String) async {
        await activity(id)?.end(nil, dismissalPolicy: .immediate)
    }

    func endAllNow() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for activity in TimerActivity.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }

    /// Goes stale when the time is up, which is how the activity knows to say
    /// so if a paused Hush is asleep by then.
    private func content(_ state: TimerActivityState) -> ActivityContent<TimerActivityState> {
        ActivityContent(state: state, staleDate: state.end)
    }

    private func activity(_ id: String) -> TimerActivity? {
        TimerActivity.activities.first { $0.id == id }
    }
}
#else
/// Live Activities are an iPhone and iPad feature; the Mac app calls the same
/// hooks and nothing happens.
final class TimerActivityController {
    static let shared = TimerActivityController()
    func follow(_ player: PlayerViewModel) {}
    func settle() async {}
}
#endif
