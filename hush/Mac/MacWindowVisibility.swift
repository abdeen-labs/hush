#if os(macOS)
import AppKit
import SwiftUI

/// Reports whether any of the hosting window can be seen. A window that's
/// closed, minimized, hidden, on another Space or fully covered draws
/// nothing, so the seascape stops there.
struct HushWindowVisibility: NSViewRepresentable {
    @Binding var isVisible: Bool
    var onWindow: (NSWindow?) -> Void = { _ in }

    func makeNSView(context: Context) -> ProbeView { ProbeView() }

    func updateNSView(_ view: ProbeView, context: Context) {
        view.report = { visible in
            if isVisible != visible { isVisible = visible }
        }
        view.onWindow = onWindow
    }

    final class ProbeView: NSView {
        var report: (Bool) -> Void = { _ in }
        var onWindow: (NSWindow?) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(occlusionChanged),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window
                )
            }
            // After the update that attached this view: reporting writes
            // SwiftUI state.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                onWindow(window)
                occlusionChanged()
            }
        }

        @objc private func occlusionChanged() {
            report(window?.occlusionState.contains(.visible) ?? false)
        }
    }
}

extension View {
    /// Changes land at once while the window can't be seen. SwiftUI never
    /// finishes an animation nobody can see, and keeps working on it.
    func hushAnimates(while isVisible: Bool) -> some View {
        transaction { transaction in
            guard !isVisible else { return }
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .environment(\.isWindowInSight, isVisible)
    }
}
#endif
