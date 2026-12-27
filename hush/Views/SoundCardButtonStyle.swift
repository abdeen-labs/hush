import SwiftUI

/// Press handling for previewable Add Sound cards: a tap adds or removes the
/// sound, a long press previews it. A PrimitiveButtonStyle owns both gestures,
/// so a long press never also fires the add when the finger lifts (a regular
/// Button with a long-press gesture attached does both). VoiceOver still
/// activates the Button's action as usual.
struct SoundCardButtonStyle: PrimitiveButtonStyle {
    let onLongPress: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        SoundCardButton(configuration: configuration, onLongPress: onLongPress)
    }
}

private struct SoundCardButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let onLongPress: () -> Void

    /// How long a press counts as a preview, not a tap.
    private static let longPress: TimeInterval = 0.4

    @State private var isPressed = false
    @State private var pressStart: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(isPressed ? 0.8 : 1)
            .animation(HushMotion.quick, value: isPressed)
            .contentShape(RoundedRectangle(cornerRadius: SoundCard.radius, style: .continuous))
            .onTapGesture {
                // Inside a scroll view the long press can recognize late, and
                // a finger lifted in that gap would land here as a tap.
                if let pressStart, Date.now.timeIntervalSince(pressStart) >= Self.longPress {
                    onLongPress()
                } else {
                    configuration.trigger()
                }
                pressStart = nil
            }
            .onLongPressGesture(minimumDuration: Self.longPress) {
                pressStart = nil
                onLongPress()
            } onPressingChanged: { pressing in
                isPressed = pressing
                if pressing {
                    pressStart = .now
                } else {
                    forgetPress(startedAt: pressStart)
                }
            }
    }

    /// A press a scroll cancels gets no tap, so its start would linger and
    /// turn the next quick tap into a preview. The wait lets a real tap,
    /// which can arrive just after the finger lifts, read it first.
    private func forgetPress(startedAt start: Date?) {
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            if pressStart == start { pressStart = nil }
        }
    }
}

/// One sound in the library, painted in its mood. A sliver of water sits at
/// the bottom; adding the sound floods the card.
struct SoundCard: View {
    static let radius: CGFloat = 18
    static let leadingInset: CGFloat = 12
    static let iconWidth: CGFloat = 20

    let sound: PickerSound
    /// Second line, for rows that mix categories.
    var caption: String?
    var isInMix = false
    /// The caller lays a preview button over the leading edge, so the
    /// sound's own icon stays out of its way.
    var hasPreview = false
    var isPreviewing = false
    /// User import whose file is gone.
    var isMissing = false
    /// The mix is full, so tapping can't add it.
    var isDimmed = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth = SoundCard.iconWidth

    var body: some View {
        let palette = SeascapePalette.palette(for: sound.mood, isDark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)

        HStack(spacing: 8) {
            Image(systemName: isMissing ? "exclamationmark.triangle.fill" : sound.icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isMissing ? HushPalette.danger : HushPalette.textPrimary)
                .opacity(hasPreview ? 0 : 1)
                .frame(width: iconWidth)

            VStack(alignment: .leading, spacing: 1) {
                Text(sound.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(HushPalette.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
                if isMissing {
                    Text("Missing file")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(HushPalette.danger)
                } else if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(HushPalette.textPrimary.opacity(0.72))
                        .lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)

            Spacer(minLength: 0)

            Image(systemName: isInMix ? "checkmark" : "plus")
                .font(.footnote.weight(isInMix ? .bold : .semibold))
                .foregroundStyle(HushPalette.textPrimary.opacity(isInMix ? 1 : 0.6))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .padding(.leading, Self.leadingInset)
        .padding(.trailing, 14)
        .padding(.top, 9)
        // Tall text would otherwise wade into the water.
        .padding(.bottom, caption == nil ? 9 : 14)
        .frame(maxWidth: .infinity, minHeight: 58, maxHeight: .infinity)
        .background {
            ZStack {
                palette.cardFill.color
                TideShape(level: isInMix ? 1 : 0.16, phase: phase)
                    .fill(palette.tideFill.color)
            }
        }
        .clipShape(shape)
        // The outline backs up the fill, so "in the mix" never rests on
        // color alone; the plus turns into a checkmark too.
        .overlay(shape.strokeBorder(HushPalette.textPrimary, lineWidth: 1.5)
            .opacity(isInMix || isPreviewing ? 0.8 : 0))
        .opacity(isDimmed ? 0.5 : 1)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.55), value: isInMix)
        .animation(HushMotion.quick, value: isPreviewing)
        .animation(HushMotion.quick, value: isDimmed)
    }

    /// Stable across launches, unlike `hashValue`.
    private var phase: Double {
        Double(sound.id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % 63) / 10
    }
}
