import Foundation

/// One-shot handoff from onboarding to the player. ContentView only flips
/// `hasCompletedOnboarding`, and the view model lives there, so the last
/// onboarding button raises a request and the player's first appearance
/// consumes it to load and play a scene.
enum OnboardingHandoff {
    private enum Request {
        case firstScene
        case scene(UUID)
    }

    private static var request: Request?

    static func requestStartFirstScene() {
        request = .firstScene
    }

    /// Asks for the scene that matches what was picked during onboarding.
    static func requestStart(sceneID: UUID) {
        request = .scene(sceneID)
    }

    /// The scene to load and play, or nil when onboarding didn't just finish.
    /// Clears the request. `scenes` is the list as the user sees it; a
    /// requested scene that isn't in it falls back to the first one.
    static func consumeScene(in scenes: [Preset]) -> Preset? {
        defer { request = nil }
        switch request {
        case nil: return nil
        case .firstScene: return scenes.first
        case .scene(let id): return scenes.first { $0.id == id } ?? scenes.first
        }
    }

    /// True once per request; clears it. Ignores which scene was asked for.
    static func consumeStartFirstScene() -> Bool {
        defer { request = nil }
        return request != nil
    }
}
