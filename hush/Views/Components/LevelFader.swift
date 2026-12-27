import SwiftUI

/// A layer's level as one wide capsule: the fill is the level, and dragging
/// anywhere on it sets it. The name sits inside, so rows line up and long
/// names have the full width.
///
/// To assistive technology it's a plain slider.
struct LevelFader: View {
    let title: String
    let icon: String
    @Binding var level: Float
    /// Color of the filled part. Use the mood's wave color.
    var tint: Color = HushPalette.accentSoft
    var height: CGFloat = 52
    /// Space the row's own trailing controls need (they're overlaid by the
    /// caller, above the fader's drag area).
    var trailingInset: CGFloat = 0
    /// Shown, and spoken, instead of the percentage.
    var value: (shown: String, spoken: String)?
    /// How far one VoiceOver adjustment moves it.
    var step: Float = 0.05
    /// Called when a drag ends.
    var onCommit: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 24
    @State private var width: CGFloat = 0
    @State private var dragStart: Float?

    private var isDragging: Bool { dragStart != nil }
    private var percent: Int { Int((level * 100).rounded()) }

    var body: some View {
        // A named value ("0.5 s") gets its own line at accessibility sizes,
        // so neither it nor the title is cut short.
        let isStacked = value != nil && dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if !isStacked {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: iconWidth)
            }
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(isStacked ? nil : 2)
                .minimumScaleFactor(isStacked ? 1 : 0.85)
            if !isStacked {
                Spacer(minLength: 8)
            }
            Text(value?.shown ?? "\(percent)%")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .opacity(isDragging ? 1 : 0.75)
        }
        .foregroundStyle(HushPalette.textPrimary)
        .padding(.leading, 16)
        .padding(.trailing, trailingInset > 0 ? trailingInset : 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .background(alignment: .leading) { fill }
        .clipShape(shape)
        .hushGlass(in: shape)
        .contentShape(shape)
        .scaleEffect(isDragging && !reduceMotion ? 1.015 : 1)
        .animation(reduceMotion ? nil : HushMotion.quick, value: isDragging)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(FaderDrag(onChanged: dragged, onEnded: ended))
        .sensoryFeedback(.selection, trigger: Int(level * 10))
        .sensoryFeedback(.impact(weight: .light), trigger: level == 0 || level == 1) { _, atEnd in atEnd }
        .accessibilityRepresentation {
            Slider(value: $level, in: 0...1, step: step) { Text(title) }
                .accessibilityValue(value?.spoken ?? "\(percent) percent")
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: min(height / 2, 26), style: .continuous)
    }

    private var fill: some View {
        Rectangle()
            .fill(tint.opacity(isDragging ? 0.72 : 0.5))
            .overlay(alignment: .trailing) {
                // The waterline: full height, so where it passes behind the
                // name it reads as an edge and not as part of a letter.
                Rectangle()
                    .fill(HushPalette.textPrimary.opacity(isDragging ? 0.9 : 0.28))
                    .frame(width: isDragging ? 2.5 : 1)
                    .opacity(level > 0.01 && level < 0.995 ? 1 : 0)
            }
            .frame(width: max(0, width * CGFloat(level)))
            .accessibilityHidden(true)
    }

    private func dragged(_ translation: CGFloat) {
        guard width > 0 else { return }
        let start = dragStart ?? level
        if dragStart == nil { dragStart = start }
        level = Self.level(from: start, translation: translation, width: width)
    }

    private func ended() {
        dragStart = nil
        onCommit()
    }

    /// Level after dragging `translation` points across a fader `width` wide.
    nonisolated static func level(from start: Float, translation: CGFloat, width: CGFloat) -> Float {
        guard width > 0 else { return start }
        return min(1, max(0, start + Float(translation / width)))
    }
}

/// Horizontal drags only. On iOS a UIKit pan that refuses vertical movement
/// keeps the faders usable inside a scroll view: SwiftUI's DragGesture would
/// either block the scroll or lose the drag to it.
private struct FaderDrag: ViewModifier {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(HorizontalPan(onChanged: onChanged, onEnded: onEnded))
        #else
        content.gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { onChanged($0.translation.width) }
                .onEnded { _ in onEnded() }
        )
        #endif
    }
}

#if os(iOS)
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: onChanged(pan.translation(in: pan.view).x)
        case .ended, .cancelled, .failed: onEnded()
        default: break
        }
    }
}
#endif
