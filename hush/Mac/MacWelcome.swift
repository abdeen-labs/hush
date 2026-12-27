#if os(macOS)
import SwiftUI

/// The first thing a new listener sees: the moon at rest, one line, one
/// button. Pressing it opens the app, and the moon rises.
struct MacWelcome: View {
    let viewModel: PlayerViewModel
    let isVisible: Bool
    let onStart: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            MixSeascape(viewModel: viewModel, moonX: 0.5, horizon: 0.42, moonRadius: 0.2, isVisible: isVisible)
                .ignoresSafeArea()

            GeometryReader { proxy in
                VStack(spacing: 14) {
                    Text("Focus sounds you shape yourself.")
                        .font(.system(size: 40, weight: .semibold, design: .serif))
                        .foregroundStyle(HushPalette.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("Rain, fire, noise and tones, up to six at once. No account, no tracking.")
                        .font(.title3)
                        .foregroundStyle(HushPalette.textPrimary.opacity(0.8))
                        .multilineTextAlignment(.center)
                    Button(action: onStart) {
                        Text("Start Listening")
                            .font(.headline)
                            .foregroundStyle(HushPalette.onAccent)
                            .padding(.horizontal, 28)
                            .frame(height: 44)
                            .background(MacPlayButton.fill(for: viewModel, in: colorScheme), in: Capsule())
                    }
                    .buttonStyle(HushPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 16)
                }
                .padding(.horizontal, 40)
                .frame(maxWidth: .infinity)
                .padding(.top, proxy.size.height * 0.56)
            }
        }
        .frame(minWidth: 680)
    }
}
#endif
