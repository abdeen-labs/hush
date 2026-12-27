import SwiftUI

/// Small bridges for modifiers that exist on only one platform, so shared
/// views don't fill up with `#if`.
extension View {
    func hushInlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    func hushGroupedList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset)
        #endif
    }

    /// The floating-control surface: Liquid Glass where the system has it, a
    /// blur with a hairline where it doesn't. For controls that sit on the
    /// seascape (faders, transport, pills), not for content rows.
    func hushGlass(in shape: some InsettableShape, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(HushGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

private struct HushGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(HushPalette.surface), in: shape)
                .overlay(shape.strokeBorder(HushPalette.outlineStrong, lineWidth: 1))
        } else if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            content
                .background(shape.fill(tint?.opacity(0.35) ?? .clear))
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(HushPalette.outlineStrong, lineWidth: 1))
        }
    }
}
