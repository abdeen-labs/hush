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
    /// How the layer moves, when it does: a small mark by the level.
    var motion: LayerMotion = .still
    /// Called when a drag ends.
    var onCommit: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isWindowInSight) private var isWindowInSight
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth: CGFloat = 24
    @State private var width: CGFloat = 0
    @State private var dragStart: Float?

    private var isDragging: Bool { dragStart != nil }
    private var percent: Int { Int((level * 100).rounded()) }

    private var spokenValue: String {
        let level = value?.spoken ?? "\(percent) percent"
        return motion == .still ? level : "\(level), \(motion.label)"
    }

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
            if motion != .still {
                MotionMark(motion: motion)
                    .opacity(0.75)
                    .transition(.opacity)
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
        .animation(reduceMotion ? nil : HushMotion.standard, value: motion)
        .background { fill }
        .clipShape(shape)
        .hushGlass(in: shape)
        .contentShape(shape)
        .scaleEffect(isDragging && !reduceMotion ? 1.015 : 1)
        .animation(reduceMotion ? nil : HushMotion.quick, value: isDragging)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(FaderDrag(onChanged: dragged, onEnded: ended))
        .sensoryFeedback(trigger: Detent(level)) { old, new in
            // Only under the finger: a level that arrives with a scene or an
            // Undo isn't something you felt.
            guard isDragging else { return nil }
            return new.isEnd ? .impact(weight: .light) : (old.isEnd ? nil : .selection)
        }
        .accessibilityRepresentation {
            Slider(value: $level, in: 0...1, step: step) { Text(title) }
                .accessibilityValue(spokenValue)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: min(height / 2, 26), style: .continuous)
    }

    /// Drawn from the level itself, never from a measured width: that comes a
    /// frame late, and a new or resized row would fill up from empty.
    private var fill: some View {
        ZStack {
            Rectangle()
                .fill(tint)
                .animation(HushMotion.sea(reduceMotion: reduceMotion), value: tint)
                // A new fill each time a Mac window goes or comes back: one
                // hidden halfway through a color would never finish it.
                .id(isWindowInSight)
                .opacity(isDragging ? 0.72 : 0.5)
                .clipShape(LevelShape(level: CGFloat(level)))
            // The waterline: full height, so where it passes behind the
            // name it reads as an edge and not as part of a letter.
            LevelShape(level: CGFloat(level), line: isDragging ? 2.5 : 1)
                .fill(HushPalette.textPrimary.opacity(isDragging ? 0.9 : 0.28))
                .opacity(level > 0.01 && level < 0.995 ? 1 : 0)
        }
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

extension LevelFader {
    /// Where a level sits for the fingertip: a tick per tenth, a tap at
    /// either end.
    nonisolated struct Detent: Equatable {
        let step: Int
        let isEnd: Bool

        init(_ level: Float) {
            step = Int(level * 10)
            isEnd = level <= 0 || level >= 1
        }
    }
}

extension EnvironmentValues {
    /// Off while the Mac window around a view can't be seen.
    @Entry var isWindowInSight = true
}

/// A sound on its path: along a line for Sway, around a ring for Orbit. It
/// stands still, so a mix that moves costs no more to draw than one that
/// doesn't.
private struct MotionMark: View {
    let motion: LayerMotion
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 13

    var body: some View {
        ZStack {
            if motion == .orbit {
                Circle().strokeBorder(lineWidth: size * 0.1).padding(size * 0.08)
            } else {
                Capsule().frame(height: size * 0.1)
            }
            Circle()
                .frame(width: size * 0.4, height: size * 0.4)
                .offset(x: size * 0.28, y: motion == .orbit ? -size * 0.28 : 0)
        }
        .frame(width: size, height: size)
        .id(motion)
        .transition(.opacity)
    }
}

/// The part of a fader up to its level or, with `line`, only its edge.
private struct LevelShape: Shape {
    var level: CGFloat
    var line: CGFloat?

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(level, line ?? 0) }
        set {
            level = newValue.first
            if line != nil { line = newValue.second }
        }
    }

    func path(in rect: CGRect) -> Path {
        let edge = rect.width * level
        let start = line.map { max(0, edge - $0) } ?? 0
        return Path(CGRect(x: rect.minX + start, y: rect.minY, width: edge - start, height: rect.height))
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
