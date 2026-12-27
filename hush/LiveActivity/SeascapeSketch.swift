import SwiftUI

/// The seascape in plain shapes: sky, moon, four waves. For places the Metal
/// version can't draw (Live Activities, share previews).
///
/// Shapes rather than a `Canvas`, so the system can animate the moon between
/// two Live Activity updates.
struct SeascapeSketch: View {
    let palette: SeascapePalette
    let isDark: Bool
    /// Same scale as `SeascapeState.altitude`: 1 is high in the sky, 0 is
    /// half behind the water, -1 has fully set.
    var altitude: Double = 1
    var moonX: Double = 0.5
    /// Back wave's height as a fraction of the view, from the top.
    var horizon: Double = 0.62
    /// Moon radius as a fraction of the view's height.
    var moonRadius: Double = 0.17
    /// Wave height as a fraction of the view's height.
    var swell: Double = 0.028
    /// Clear sky above the moon at its highest, as a fraction of the height.
    var headroom: Double = 0.1

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let radius = size.height * moonRadius
            let center = CGPoint(x: size.width * moonX, y: moonY(in: size.height))

            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [palette.skyTop.color, palette.skyBottom.color],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: horizon)
                )
                // Specks of dirt, at the size of a Dynamic Island glyph.
                if isDark, size.height >= 48 {
                    SketchStars()
                        .fill(palette.moon.color.opacity(0.5))
                        .frame(height: size.height * horizon)
                }
                glow(radius: radius)
                    .position(center)
                moon(radius: radius)
                    .position(center)
                ForEach(0..<4, id: \.self) { index in
                    SketchWave(index: index, top: waveTop(index), swell: swell)
                        .fill(palette.waves[index].color)
                    if index < 3 {
                        SketchReflection(index: index)
                            .fill(palette.moon.color.opacity(reflectionOpacity(index)))
                            .frame(width: radius * 2.4, height: size.height * waveGap * 0.7)
                            .position(x: center.x, y: size.height * (waveTop(index) + waveGap * 0.62))
                    }
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private var waveGap: Double { (1 - horizon) / 4 }

    private func waveTop(_ index: Int) -> Double { horizon + waveGap * Double(index) }

    private func moonY(in height: Double) -> Double {
        let radius = moonRadius * height
        let water = horizon * height
        let highest = headroom * height + radius
        return altitude > 0
            ? water - altitude * (water - highest)
            // Past the crest of the back wave, so nothing is left showing.
            : water - altitude * (radius + swell * height * 1.5)
    }

    /// The path of light fades with the moon.
    private func reflectionOpacity(_ index: Int) -> Double {
        let light = max(0, min(1, (altitude + 1) * 0.6))
        return light * (isDark ? 0.34 : 0.55) * (1 - 0.25 * Double(index))
    }

    private func glow(radius: Double) -> some View {
        let reach = radius * 3.6
        return Circle()
            .fill(RadialGradient(
                colors: [palette.glow.color.opacity(isDark ? 0.75 : 0.9), palette.glow.color.opacity(0)],
                center: .center, startRadius: radius * 0.8, endRadius: reach
            ))
            .frame(width: reach * 2, height: reach * 2)
    }

    private func moon(radius: Double) -> some View {
        ZStack {
            Circle().fill(palette.moon.color)
            // The same soft seas as the shader's moon.
            Group {
                Circle().frame(width: radius * 0.72).offset(x: -radius * 0.3, y: -radius * 0.26)
                Circle().frame(width: radius * 0.5).offset(x: radius * 0.34, y: -radius * 0.04)
                Circle().frame(width: radius * 0.4).offset(x: -radius * 0.12, y: radius * 0.44)
            }
            .foregroundStyle(palette.glow.color.opacity(isDark ? 0.15 : 0.1))
            .blur(radius: radius * 0.09)
        }
        .frame(width: radius * 2, height: radius * 2)
    }
}

/// One wave, filled down to the bottom edge.
private nonisolated struct SketchWave: Shape {
    let index: Int
    let top: Double
    let swell: Double

    func path(in rect: CGRect) -> Path {
        // Wavelength follows the height, so a wide strip gets more waves
        // rather than stretched ones.
        let wavelength = max(rect.height * 2.1, 60) * (1 - 0.08 * Double(index))
        let steps = max(24, Int(rect.width / 4))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for step in 0...steps {
            let x = rect.width * Double(step) / Double(steps)
            let angle = x / wavelength * 2 * .pi + Double(index) * 2.3 + 0.6
            let y = top + swell * (sin(angle) + 0.3 * sin(angle * 2.1 + Double(index)))
            path.addLine(to: CGPoint(x: rect.minX + x, y: rect.minY + y * rect.height))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Broken moonlight on the water under the moon.
private nonisolated struct SketchReflection: Shape {
    let index: Int

    func path(in rect: CGRect) -> Path {
        let dashes: [(x: Double, y: Double, width: Double)] = [
            (0.46, 0.10, 0.52), (0.60, 0.42, 0.34), (0.40, 0.72, 0.44),
        ]
        var path = Path()
        for (number, dash) in dashes.enumerated() {
            let shift = 0.09 * sin(Double(index * 3 + number) * 1.9)
            let height = max(1, rect.height * 0.12)
            let width = rect.width * dash.width
            path.addEllipse(in: CGRect(
                x: rect.minX + rect.width * (dash.x + shift) - width / 2,
                y: rect.minY + rect.height * dash.y,
                width: width, height: height
            ))
        }
        return path
    }
}

private nonisolated struct SketchStars: Shape {
    /// Hand-placed, clear of the middle where the moon travels.
    private static let spots: [(x: Double, y: Double, size: Double)] = [
        (0.06, 0.24, 1.2), (0.17, 0.10, 0.9), (0.27, 0.46, 0.8), (0.36, 0.16, 1.3), (0.44, 0.62, 0.8),
        (0.66, 0.14, 1.0), (0.73, 0.52, 0.8), (0.82, 0.26, 1.3), (0.91, 0.58, 0.9), (0.96, 0.12, 1.1),
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for spot in Self.spots {
            path.addEllipse(in: CGRect(
                x: rect.minX + rect.width * spot.x, y: rect.minY + rect.height * spot.y,
                width: spot.size, height: spot.size
            ))
        }
        return path
    }
}
