import Foundation
import SwiftUI
import Testing
@testable import hush

// Several windows on one player, as on an iPad.

@MainActor
@Suite(.serialized)
struct WindowTests {
    /// Phase changes save the session and timer; put back what was there.
    private func preservingSession(_ body: () throws -> Void) rethrows {
        let keys = ["lastSessionSources", "timerEndDate", "timerDuration", "timerPlayChimeOnEnd",
                    "autoResumeLast", "hasCompletedOnboarding"]
        let defaults = UserDefaults.standard
        let saved = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try body()
    }

    @Test func oneWindowLeavingKeepsTheChime() {
        preservingSession {
            let vm = PlayerViewModel()
            vm.timerState.playChimeOnEnd = true
            let left = UUID(), right = UUID()
            vm.handleScenePhaseChange(.active, in: left)
            vm.handleScenePhaseChange(.active, in: right)

            vm.handleScenePhaseChange(.background, in: left)
            #expect(vm.shouldChimeOnTimerEnd(wasPlaying: true), "The other window is still in front")

            vm.handleScenePhaseChange(.background, in: right)
            #expect(!vm.shouldChimeOnTimerEnd(wasPlaying: true))
        }
    }

    @Test func repeatedReportsCountOnce() {
        preservingSession {
            let vm = PlayerViewModel()
            vm.timerState.playChimeOnEnd = true
            let window = UUID()
            // `onAppear` and the phase change both report the same window.
            vm.handleScenePhaseChange(.active, in: window)
            vm.handleScenePhaseChange(.active, in: window)
            vm.handleScenePhaseChange(.inactive, in: window)
            #expect(!vm.shouldChimeOnTimerEnd(wasPlaying: true))
        }
    }

    @Test func alertStaysInOneWindowAndMovesWhenItLeaves() {
        preservingSession {
            let vm = PlayerViewModel()
            let left = UUID(), right = UUID()
            #expect(vm.alertWindow == nil)
            vm.handleScenePhaseChange(.active, in: left)
            vm.handleScenePhaseChange(.active, in: right)
            #expect(vm.alertWindow == left, "A second window doesn't take the alert away")

            vm.handleScenePhaseChange(.inactive, in: left)
            #expect(vm.alertWindow == right)

            vm.handleScenePhaseChange(.inactive, in: right)
            #expect(vm.alertWindow == right, "With no window in front it waits")

            vm.handleScenePhaseChange(.active, in: left)
            #expect(vm.alertWindow == left)
        }
    }

    @Test func storageFailureIsReportedOnce() {
        let vm = PlayerViewModel()
        vm.reportStorageFailure("Couldn't open")
        #expect(vm.activeAlert == .storage("Couldn't open"))
        vm.dismissActiveAlert()
        vm.reportStorageFailure("Couldn't open")
        #expect(vm.activeAlert == nil, "A new window must not bring it back")
    }

    @Test func secondWindowDoesNotReplaceTheMix() {
        preservingSession {
            let defaults = UserDefaults.standard
            defaults.set(true, forKey: "hasCompletedOnboarding")
            defaults.set(true, forKey: "autoResumeLast")
            let earlier = PlayerViewModel()
            earlier.replaceActiveSources(with: [SoundSource(type: .pinkNoise, volume: 0.3)], preset: nil, animated: false)
            earlier.saveLastSession()

            let vm = PlayerViewModel()
            vm.autoResumeIfNeeded()
            #expect(vm.activeSources.map(\.type) == [.pinkNoise])
            vm.stop()

            vm.replaceActiveSources(with: [SoundSource(type: .brownNoise, volume: 0.3)], preset: nil, animated: false)
            vm.autoResumeIfNeeded()
            #expect(vm.activeSources.map(\.type) == [.brownNoise])
            #expect(!vm.isPlaying)
        }
    }

    #if os(iOS)
    @Test func sheetsBelongToTheirWindow() {
        let left = WindowState(), right = WindowState()
        left.showSettings = true
        left.showTimer = true
        #expect(!right.showSettings && !right.showTimer)
        #expect(left.id != right.id)
        left.closeSheets()
        #expect(!left.showSettings && !left.showTimer)
    }
    #endif
}
