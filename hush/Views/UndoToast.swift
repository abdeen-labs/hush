import Accessibility
import SwiftUI

/// The transient "did X — Undo" bar above the transport. One shape and one
/// lifetime for every undoable action (hiding a scene, removing a layer).
/// The host shows at most one: a newer action's toast replaces the older
/// one, and the older Undo goes with it.
struct UndoToast: View {
    /// Identity of the action. A new id restarts the timeout and the
    /// announcement even when the toast stays on screen.
    let id: UUID
    let icon: String
    let message: String
    /// Posted when the toast appears, so VoiceOver users learn Undo exists.
    let announcement: String
    let undoAccessibilityLabel: String
    let onUndo: () -> Void
    /// The timeout ran out; the host drops the toast and its undo record.
    let onExpire: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @ScaledMetric(relativeTo: .footnote) private var undoMinSize: CGFloat = 44

    /// Transient by design, with a lasting way back elsewhere (Settings →
    /// Show Hidden Scenes, the sound picker). VoiceOver users get longer to
    /// reach the button.
    static func lifetime(voiceOverEnabled: Bool) -> Duration {
        .seconds(voiceOverEnabled ? 12 : 5)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: HushRadius.lg, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(HushPalette.textPrimary)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundStyle(HushPalette.textPrimary)
            Spacer(minLength: 8)
            Button(action: onUndo) {
                Text("Undo")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(HushPalette.textPrimary)
                    .frame(minWidth: undoMinSize, minHeight: undoMinSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HushPressButtonStyle())
            .accessibilityLabel(undoAccessibilityLabel)
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 3)
        // Mostly opaque: it floats over scrolling posters, and plain glass
        // let their titles read through.
        .background(HushPalette.surface.opacity(0.72), in: shape)
        .hushGlass(in: shape)
        .frame(maxWidth: 460)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .task(id: id) {
            AccessibilityNotification.Announcement(announcement).post()
            try? await Task.sleep(for: Self.lifetime(voiceOverEnabled: voiceOverEnabled))
            guard !Task.isCancelled else { return }
            onExpire()
        }
    }
}
