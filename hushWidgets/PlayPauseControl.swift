import AppIntents
import SwiftUI
import WidgetKit

/// Play or pause from Control Center, the Lock Screen, or the Action button.
///
/// A button, not a toggle: the extension shares no storage with the app, so
/// it can't know whether something is playing, and a switch would lie.
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dev.abdeen.hush.control.playpause") {
            ControlWidgetButton(action: PlayPauseIntent()) {
                Label("Hush", systemImage: "playpause.fill")
            }
        }
        .displayName("Play or Pause")
        .description("Plays your last mix, or pauses it.")
    }
}
