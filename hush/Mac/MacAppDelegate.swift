#if os(macOS)
import AppKit

/// The parts of a Mac app's life SwiftUI scenes don't cover: running with no
/// window, coming back from the Dock, and leaving quietly.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private var keyMonitor: MacSpaceKeyMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MacModel.shared?.start()
        keyMonitor = MacSpaceKeyMonitor()
        if Self.launchedAtLogin, UserDefaults.standard.object(forKey: MacPrefs.showsMenuBarExtra) as? Bool ?? true {
            // Opened by the system, not by hand: wait in the menu bar.
            MacModel.shared?.closeWindowAtLaunch()
        }
    }

    private static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// Closing the window leaves the sound playing.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // The menu bar panel can count as a visible window, so ask about the
        // main one.
        MacModel.shared?.showMainWindow()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MacModel.shared?.appDidBecomeActive()
    }

    func applicationDidResignActive(_ notification: Notification) {
        MacModel.shared?.appDidResignActive()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MacModel.shared?.appWillTerminate()
    }
}

/// Space plays and pauses from the menu, but a menu shortcut without
/// Command would also swallow the spaces typed into a text field. This hands
/// those to the field before the menu sees them.
final class MacSpaceKeyMonitor {
    private var monitor: Any?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let responder = Self.textTaking(event, in: event.window?.firstResponder) else { return false }
                responder.keyDown(with: event)
                return true
            }
            return consumed ? nil : event
        }
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    /// The responder that should get this key ahead of the menu: a text
    /// field being edited, or a control reached with full keyboard access.
    static func textTaking(_ event: NSEvent, in responder: NSResponder?) -> NSResponder? {
        guard event.keyCode == 49,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        if let text = responder as? NSText, text.isEditable { return text }
        if NSApplication.shared.isFullKeyboardAccessEnabled, let control = responder as? NSControl,
           !(control is NSTableView) { return control }
        return nil
    }
}
#endif
