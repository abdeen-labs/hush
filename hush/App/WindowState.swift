#if os(iOS)
import Foundation
import Observation

/// What belongs to one window. An iPad can show several, all driving the same
/// player, so anything that opens in just one of them lives here.
@Observable
final class WindowState {
    let id = UUID()
    var showTimer = false
    var showSettings = false

    /// Makes room for a scene link. Neither sheet holds anything unsaved.
    func closeSheets() {
        showTimer = false
        showSettings = false
    }
}
#endif
