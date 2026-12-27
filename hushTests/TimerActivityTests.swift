#if os(iOS)
import Foundation
import SwiftUI
import Testing
@testable import hush

@MainActor
private final class FakeActivities: TimerActivityClient {
    enum Refused: Error { case notInFront }

    var runningIDs: [String] = []
    var started: [TimerActivityState] = []
    var updates: [TimerActivityState] = []
    var ended: [String] = []
    var refuses = false

    func start(_ state: TimerActivityState) throws -> String {
        if refuses { throw Refused.notInFront }
        started.append(state)
        let id = "activity-\(started.count)"
        runningIDs.append(id)
        return id
    }

    func update(_ id: String, to state: TimerActivityState) async { updates.append(state) }

    func end(_ id: String) async {
        ended.append(id)
        runningIDs.removeAll { $0 == id }
    }

    func endAllNow() { runningIDs = [] }
}

/// Lets the observation callback queue its sync, then waits for it.
@MainActor
private func settle(_ controller: TimerActivityController) async {
    await Task.yield()
    await Task.yield()
    await controller.settle()
}

@MainActor
@Suite(.serialized)
struct TimerActivityControllerTests {
    private let activities = FakeActivities()

    private func makePlayer() -> PlayerViewModel {
        for key in ["timerEndDate", "timerDuration"] { UserDefaults.standard.removeObject(forKey: key) }
        let player = PlayerViewModel()
        player.replaceActiveSources(with: Preset.builtIn[0].sources, preset: Preset.builtIn[0], animated: false)
        return player
    }

    @Test func startsWithTheTimerAndEndsWithIt() async {
        let player = makePlayer()
        let controller = TimerActivityController(client: activities)
        controller.follow(player)
        await settle(controller)
        #expect(activities.started.isEmpty)

        player.isPlaying = true
        player.timerState.start(duration: 1500)
        await settle(controller)
        #expect(activities.started.count == 1)
        #expect(activities.started.first?.sceneName == Preset.builtIn[0].name)
        #expect(activities.started.first?.altitude == 1)

        player.timerState.clear()
        await settle(controller)
        #expect(activities.ended == ["activity-1"])
        #expect(activities.started.count == 1)
    }

    @Test func pauseAndSceneChangeUpdateIt() async {
        let player = makePlayer()
        let controller = TimerActivityController(client: activities)
        controller.follow(player)
        player.isPlaying = true
        player.timerState.start(duration: 1500)
        await settle(controller)

        player.isPlaying = false
        await settle(controller)
        #expect(activities.updates.last?.isPlaying == false)
        #expect(activities.updates.last?.altitude == 0)

        let fire = Preset(name: "Hearth", icon: "flame.fill", sources: [SoundSource(type: .fire)], isBuiltIn: false)
        player.replaceActiveSources(with: fire.sources, preset: fire, animated: false)
        await settle(controller)
        #expect(activities.updates.last?.sceneName == "Hearth")
        #expect(activities.updates.last?.mood == .ember)
        #expect(activities.started.count == 1)
    }

    @Test func aWholeTimerTakesFewUpdates() async throws {
        let player = makePlayer()
        let controller = TimerActivityController(client: activities)
        controller.follow(player)
        player.isPlaying = true
        player.timerState.start(duration: 1500)
        await settle(controller)

        let end = try #require(player.timerState.endDate)
        for second in stride(from: 1499.0, to: 0, by: -1) {
            player.timerState.syncRemaining(now: end.addingTimeInterval(-second))
            await controller.settle()
        }
        #expect((20...31).contains(activities.updates.count), "\(activities.updates.count) updates")
        let altitudes = activities.updates.map(\.altitude)
        #expect(altitudes == altitudes.sorted(by: >))
        #expect(try #require(altitudes.last) < -0.9)
    }

    @Test func swipingItAwayKeepsItAway() async {
        let player = makePlayer()
        let controller = TimerActivityController(client: activities)
        controller.follow(player)
        player.timerState.start(duration: 1500)
        await settle(controller)

        activities.runningIDs = []
        player.isPlaying = true
        await settle(controller)
        #expect(activities.started.count == 1)

        // A new timer is a new activity.
        player.timerState.start(duration: 900)
        await settle(controller)
        #expect(activities.started.count == 2)
    }

    @Test func aRestartedTimerReusesTheActivity() async {
        let player = makePlayer()
        let controller = TimerActivityController(client: activities)
        controller.follow(player)
        player.timerState.start(duration: 1500)
        await settle(controller)
        player.timerState.start(duration: 900)
        await settle(controller)
        #expect(activities.started.count == 1)
        #expect(activities.updates.last?.end == player.timerState.endDate)
    }

    @Test func aRefusalIsRetriedOnceTheAppIsInFront() async {
        let player = makePlayer()
        let controller = TimerActivityController(client: activities)
        activities.refuses = true
        controller.follow(player)
        player.timerState.start(duration: 1500)
        await settle(controller)
        #expect(activities.started.isEmpty)

        activities.refuses = false
        controller.retryAfterRefusal()
        await settle(controller)
        #expect(activities.started.count == 1)
    }

    @Test func launchClearsLeftovers() async {
        activities.runningIDs = ["old-1", "old-2"]
        let controller = TimerActivityController(client: activities)
        controller.follow(makePlayer())
        await settle(controller)
        #expect(activities.ended.sorted() == ["old-1", "old-2"])
    }

    @Test func launchAdoptsTheActivityOfARestoredTimer() async {
        activities.runningIDs = ["old-1", "old-2"]
        let player = makePlayer()
        player.timerState.start(duration: 1500)
        let controller = TimerActivityController(client: activities)
        controller.follow(player)
        await settle(controller)
        #expect(activities.ended == ["old-2"])
        #expect(activities.started.isEmpty)
        #expect(activities.updates.count == 1)
    }
}

@MainActor
struct TimerActivityLookTests {
    /// The name and the countdown sit on the sky, small text included.
    @Test(arguments: SeascapeMood.allCases, [true, false])
    func textReadsOverEverySky(_ mood: SeascapeMood, _ isDark: Bool) {
        let palette = SeascapePalette.palette(for: mood, isDark: isDark)
        let ink = TimerActivityInk.rgb(isDark: isDark).luminance
        for sky in [palette.skyTop, palette.skyBottom] {
            let (light, dark) = (max(ink, sky.luminance), min(ink, sky.luminance))
            #expect((light + 0.05) / (dark + 0.05) >= 7)
        }
    }

    /// Writes PNGs to look at, when asked:
    /// `TEST_RUNNER_HUSH_RENDER_DIR=/some/folder xcodebuild test …`
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HUSH_RENDER_DIR"] != nil))
    func renderSheet() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["HUSH_RENDER_DIR"]))
        func state(_ mood: SeascapeMood, _ name: String, _ altitude: Double, playing: Bool = true) -> TimerActivityState {
            let end = Date.now.addingTimeInterval((altitude + 1) / 2 * 1500 + 30)
            return TimerActivityState(sceneName: name, mood: mood, start: end.addingTimeInterval(-1500), end: end,
                                      isPlaying: playing, altitude: playing ? altitude : 0)
        }
        func write(_ view: some View, _ name: String) throws {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.uiImage)
            try #require(image.pngData()).write(to: folder.appending(path: "\(name).png"))
        }
        func lockScreen(_ state: TimerActivityState, isStale: Bool = false) -> some View {
            TimerLockScreenView(state: state, isStale: isStale)
                .frame(width: 370)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }

        let names: [SeascapeMood: String] = [
            .still: "Focus", .rain: "Rainy Day", .ocean: "Shoreline", .storm: "Storm",
            .ember: "Cozy", .dawn: "Forest", .dusk: "Coffee Shop", .aurora: "Deep Work",
        ]
        try write(HStack(spacing: 14) {
            ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
                VStack(spacing: 14) {
                    ForEach(Array(SeascapeMood.allCases.enumerated()), id: \.offset) { index, mood in
                        lockScreen(state(mood, names[mood]!, 1 - Double(index) * 0.2))
                    }
                }
                .environment(\.colorScheme, scheme)
            }
        }
        .padding(20).background(Color.gray), "lock-screen-moods")

        try write(VStack(spacing: 14) {
            ForEach([1.0, 0.5, 0, -0.5, -0.94], id: \.self) { lockScreen(state(.rain, "Rainy Day", $0)) }
            lockScreen(state(.rain, "Rainy Day", 0.4, playing: false))
            lockScreen(state(.rain, "Rainy Day", -1), isStale: true)
        }
        .environment(\.colorScheme, .dark)
        .padding(20).background(Color.gray), "lock-screen-over-time")

        try write(VStack(spacing: 20) {
            ForEach([SeascapeMood.rain, .ember, .aurora], id: \.self) { mood in
                HStack(spacing: 20) {
                    ForEach([1.0, 0, -0.8], id: \.self) { altitude in
                        TimerActivityPorthole(state: state(mood, "", altitude)).frame(width: 23, height: 23)
                        TimerActivityPorthole(state: state(mood, "", altitude)).frame(width: 92, height: 92)
                    }
                }
                TimerActivitySea(state: state(mood, "", 0.5)).frame(width: 340, height: 62)
            }
        }
        .padding(24).background(.black), "dynamic-island-parts")
    }
}
#endif
