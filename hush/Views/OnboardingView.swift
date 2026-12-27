#if os(iOS)
import SwiftUI

/// What you can try on the first screen. Each is a built-in scene, so the sea
/// you see here is the one that plays next.
enum OnboardingTaste: String, CaseIterable, Identifiable {
    case rain = "Rain"
    case fire = "Fire"
    case waves = "Waves"
    case birds = "Birds"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .fire: "flame.fill"
        case .waves: "water.waves"
        case .birds: "bird.fill"
        }
    }

    /// Rainy Day, Cozy, Sleep, Forest. By ID: scenes can be renamed.
    var sceneID: UUID {
        switch self {
        case .rain: UUID(uuidString: "2CA054C9-B389-4C55-8EB2-44B3FDB4017E")!
        case .fire: UUID(uuidString: "23619273-4D24-49F5-BF09-CDBD0676A895")!
        case .waves: UUID(uuidString: "B09470AB-8773-47A8-B3F9-5A7ED57F382F")!
        case .birds: UUID(uuidString: "9AEED8A8-1B77-4A4D-9060-100C369FAC2D")!
        }
    }

    var sources: [SoundSource] {
        Preset.builtIn.first { $0.id == sceneID }?.sources ?? []
    }
}

/// First run: the moon comes up over the sea, and touching a sound changes
/// the weather. Silent until the button.
struct OnboardingView: View {
    /// Runs on the tap, while the words are still fading.
    let onStart: () -> Void
    /// The words are gone. Takes the sea as it stands.
    let onComplete: (SeascapeOpening) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Optional for previews and hosts without the launch sequence.
    @Environment(LaunchCoordinator.self) private var launch: LaunchCoordinator?
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 42

    @State private var taste: OnboardingTaste?
    @State private var hasRisen = false
    @State private var isRevealed = false
    @State private var isLeaving = false
    @State private var clock = SeascapeClock()

    private var isCovered: Bool { launch?.isOverlayPresented ?? false }

    private func seascape(in proxy: GeometryProxy) -> SeascapeState {
        let size = proxy.size
        let insets = proxy.safeAreaInsets
        var state = SeascapeState(sources: taste?.sources ?? [], isDark: colorScheme == .dark)
        // Accessibility text needs the whole sky, so the moon stays small
        // and low, off to the side.
        let isTextLarge = dynamicTypeSize.isAccessibilitySize
        state.altitude = hasRisen ? (isTextLarge ? 0.2 : 1) : 0
        // Over the words, not the screen: iPhone Duo's safe area is lopsided.
        state.moonX = (insets.leading + size.width * (isTextLarge ? 0.86 : 0.5)) / max(1, insets.leading + size.width + insets.trailing)
        state.horizon = 0.52
        state.moonRadius = isTextLarge ? 0.09 : (size.width >= 600 ? 0.12 : 0.17)
        return state
    }

    var body: some View {
        GeometryReader { proxy in
            // Scrolls only when it has to: at accessibility text sizes on
            // small phones the content outgrows the screen, and the button
            // must stay reachable.
            let sea = seascape(in: proxy)
            ScrollView {
                content(over: sea)
                    .frame(minHeight: proxy.size.height, alignment: .bottom)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .opacity(isLeaving ? 0 : 1)
            .allowsHitTesting(!isLeaving)
            .background {
                SeascapeView(state: sea, isAnimating: !isCovered, sharedClock: clock)
                    .animation(HushMotion.sea(reduceMotion: reduceMotion), value: taste)
                    .ignoresSafeArea()
            }
        }
        // The launch animation ends on this flat color and is cut away, so
        // the sea comes up out of it instead of snapping in.
        .overlay {
            HushPalette.background
                .ignoresSafeArea()
                .opacity(isRevealed ? 0 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: isCovered, initial: true) { _, covered in
            guard !covered else { return }
            withAnimation(.easeOut(duration: 0.9)) { isRevealed = true }
            withAnimation(reduceMotion ? nil : .smooth(duration: 2.8).delay(0.2)) { hasRisen = true }
        }
        .sensoryFeedback(.selection, trigger: taste)
    }

    private func content(over sea: SeascapeState) -> some View {
        VStack(spacing: 0) {
            // In the sky, the one part of the picture that stays plain in
            // every mood.
            Text("Build your own quiet.")
                .font(.system(size: min(titleSize, 60) * (sizeClass == .regular ? 1.35 : 1), weight: .semibold, design: .serif))
                .lineSpacing(-2)
                .foregroundStyle(HushPalette.textPrimary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 40)

            tastes
                .frame(maxWidth: 440)
                .padding(.bottom, 36)

            Button { start(over: sea) } label: {
                Text("Start Listening")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(HushPalette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .frame(minHeight: 58)
                    .background(Capsule().fill(HushPalette.accent))
            }
            .frame(maxWidth: 440)
            .buttonStyle(HushPrimaryButtonStyle())
            .accessibilityHint(taste.map { "Plays the \($0.rawValue.lowercased()) scene" } ?? "Plays the first scene")

            Text("No account, no tracking.\nYour scenes and sounds stay on this device.")
                .font(.footnote)
                .foregroundStyle(HushPalette.textPrimary.opacity(0.75))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var tastes: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 10) {
                ForEach(OnboardingTaste.allCases) { tasteButton($0, wide: true) }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(OnboardingTaste.allCases) {
                    tasteButton($0, wide: false).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func tasteButton(_ option: OnboardingTaste, wide: Bool) -> some View {
        let isSelected = option == taste
        return Button {
            // Tapping it again brings the still night back.
            taste = isSelected ? nil : option
        } label: {
            if wide {
                HStack(spacing: 12) {
                    Image(systemName: option.icon)
                    Text(option.rawValue)
                }
                .font(.headline)
                .foregroundStyle(iconColor(isSelected))
                .frame(maxWidth: .infinity, minHeight: 56)
                .modifier(TasteSurface(isSelected: isSelected, shape: Capsule()))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: option.icon)
                        .font(.title3)
                        .foregroundStyle(iconColor(isSelected))
                        .frame(width: 60, height: 60)
                        .modifier(TasteSurface(isSelected: isSelected, shape: Circle()))
                    Text(option.rawValue)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(HushPalette.textPrimary)
                }
            }
        }
        .buttonStyle(HushPrimaryButtonStyle())
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(HushMotion.standard, value: isSelected)
    }

    private func iconColor(_ isSelected: Bool) -> Color {
        isSelected ? HushPalette.background : HushPalette.textPrimary
    }

    private func start(over sea: SeascapeState) {
        if let taste {
            OnboardingHandoff.requestStart(sceneID: taste.sceneID)
        } else {
            OnboardingHandoff.requestStartFirstScene()
        }
        onStart()
        // Only the words leave. The sea is the player's from here.
        withAnimation(.easeOut(duration: 0.25)) { isLeaving = true } completion: {
            onComplete(SeascapeOpening(state: sea, clock: clock))
        }
    }
}

/// Glass at rest; a solid pebble, icon inverted, when chosen.
private struct TasteSurface<S: InsettableShape>: ViewModifier {
    let isSelected: Bool
    let shape: S

    func body(content: Content) -> some View {
        if isSelected {
            content.background(HushPalette.textPrimary, in: shape)
        } else {
            content.hushGlass(in: shape)
        }
    }
}
#endif
