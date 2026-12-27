import CoreGraphics
import MediaPlayer
import SwiftUI

/// The Control Center and lock screen artwork: the moon over the water, with
/// the scene's symbol on the moon. Drawn with Core Graphics so both platforms
/// share it.
enum NowPlayingArtwork {
    static let size = CGSize(width: 600, height: 600)

    static func make(symbol: String) -> MPMediaItemArtwork? {
        guard let image = render(symbol: symbol) else { return nil }
        #if os(macOS)
        let platformImage = NSImage(cgImage: image, size: size)
        #else
        let platformImage = UIImage(cgImage: image)
        #endif
        return MPMediaItemArtwork(boundsSize: size) { _ in platformImage }
    }

    static func render(symbol: String) -> CGImage? {
        let renderer = ImageRenderer(content: ArtworkView(symbol: symbol).frame(width: size.width, height: size.height))
        renderer.scale = 1
        return renderer.cgImage
    }
}

private struct ArtworkView: View {
    let symbol: String

    private let waves: [(top: CGFloat, color: Color)] = [
        (0.60, Color(red: 0.686, green: 0.757, blue: 0.729)),
        (0.70, Color(red: 0.349, green: 0.486, blue: 0.439)),
        (0.81, Color(red: 0.169, green: 0.255, blue: 0.224)),
    ]

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(Color(red: 0.063, green: 0.102, blue: 0.086)))
            let center = CGPoint(x: size.width / 2, y: size.height * 0.40)
            context.fill(Path(bounds), with: .radialGradient(
                Gradient(colors: [Color(red: 0.30, green: 0.32, blue: 0.28), .clear]),
                center: center, startRadius: 0, endRadius: size.width * 0.55
            ))
            let radius = size.width * 0.23
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(Color(red: 0.933, green: 0.898, blue: 0.827))
            )
            for (index, wave) in waves.enumerated() {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...60 {
                    let x = CGFloat(step) / 60
                    let angle = Double(x) * 2 * .pi * 1.4 + Double(index) * 1.9
                    let y = wave.top + 0.022 * CGFloat(sin(angle) + 0.35 * sin(angle * 2.1))
                    path.addLine(to: CGPoint(x: x * size.width, y: y * size.height))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(wave.color))
            }
        }
        .overlay {
            Image(systemName: symbol)
                .font(.system(size: 110, weight: .medium))
                .foregroundStyle(Color(red: 0.169, green: 0.255, blue: 0.224))
                .position(x: 300, y: 232)
        }
    }
}
