#if os(iOS)
import SwiftUI
import Testing
@testable import hush

/// The player's layout over the seascape: the title lands on the first wave,
/// the moon stays in the sky, and the words stay readable.
struct PlayerCompositionTests {

    /// Screens the app runs on: (size, top inset, pane x, pane width).
    private static let screens: [(CGSize, CGFloat, CGFloat, CGFloat)] = [
        (CGSize(width: 320, height: 568), 20, 0, 320),
        (CGSize(width: 375, height: 667), 20, 0, 375),
        (CGSize(width: 402, height: 874), 62, 0, 402),
        (CGSize(width: 466, height: 678), 0, 0, 378),
        (CGSize(width: 951, height: 669), 0, 0, 463),
        (CGSize(width: 1032, height: 1376), 32, 0, 504),
        (CGSize(width: 1376, height: 1032), 32, 0, 676),
    ]

    @Test(arguments: screens)
    func aRisenMoonClearsTheCountdown(screen: CGSize, top: CGFloat, paneX: CGFloat, paneWidth: CGFloat) {
        let layout = PlayerComposition(screen: screen, topInset: top, paneX: paneX, paneWidth: paneWidth)
        let radius = layout.moonRadius * min(screen.width, screen.height)
        let moonTop = layout.horizon * screen.height - 2.55 * radius
        #expect(moonTop >= top + PlayerComposition.countdownHeight - 0.5)
        #expect(radius >= 24)
    }

    @Test(arguments: screens)
    func theTitleSitsBetweenTheFirstTwoCrests(screen: CGSize, top: CGFloat, paneX: CGFloat, paneWidth: CGFloat) {
        let layout = PlayerComposition(screen: screen, topInset: top, paneX: paneX, paneWidth: paneWidth)
        let horizon = layout.horizon * screen.height
        let span = screen.height - horizon
        #expect(layout.titleTop > horizon + 0.02 * span)
        #expect(layout.mixTop <= horizon + 0.255 * span)
        #expect(layout.titleHeight >= 70, "room for two lines of a long name")
    }

    @Test func theMoonCentersOnItsPane() {
        let split = PlayerComposition(screen: CGSize(width: 1000, height: 700), topInset: 0, paneX: 20, paneWidth: 460)
        #expect(split.moonX == 0.25)
        let column = PlayerComposition(screen: CGSize(width: 400, height: 800), topInset: 0, paneWidth: 400)
        #expect(column.moonX == 0.5)
    }

    @Test func anUnmeasuredScreenIsHarmless() {
        let layout = PlayerComposition(screen: .zero, topInset: 0, paneWidth: 0)
        #expect(layout.moonX == 0.5)
        #expect(layout.moonRadius.isFinite)
    }
}

struct PlayerContrastTests {

    private func contrast(_ a: SeascapeRGB, _ b: SeascapeRGB) -> Double {
        (max(a.luminance, b.luminance) + 0.05) / (min(a.luminance, b.luminance) + 0.05)
    }

    @Test(arguments: SeascapeMood.allCases, [true, false])
    func theTitleReadsOnTheFirstWave(mood: SeascapeMood, isDark: Bool) {
        let palette = SeascapePalette.palette(for: mood, isDark: isDark)
        #expect(contrast(palette.inkOnFirstWave(isDark: isDark), palette.waves[0]) >= 4.5)
    }

    @Test(arguments: SeascapeMood.allCases, [true, false])
    func textReadsOnTheWavesBelow(mood: SeascapeMood, isDark: Bool) {
        // HushPalette.textPrimary, as numbers.
        let text = isDark ? SeascapeRGB(0.952, 0.948, 0.928) : SeascapeRGB(0.110, 0.100, 0.088)
        for wave in SeascapePalette.palette(for: mood, isDark: isDark).waves.dropFirst() {
            #expect(contrast(text, wave) >= 4.5)
        }
    }
}

struct PlayerScrollTests {

    @Test func depthClampsAndSteps() {
        #expect(PlayerScroll.depth(forOffset: -80) == 0)
        #expect(PlayerScroll.depth(forOffset: 0) == 0)
        #expect(PlayerScroll.depth(forOffset: 5000) == 1)
        #expect(PlayerScroll.depth(forOffset: 100) == PlayerScroll.depth(forOffset: 101), "small moves don't publish")
        #expect(PlayerScroll.depth(forOffset: 120) > PlayerScroll.depth(forOffset: 40))
    }
}

struct SceneGridLayoutTests {

    @Test func twoColumnsOnEveryPhone() {
        for width: CGFloat in [280, 335, 362, 400] {
            #expect(SceneGridLayout.columnCount(width: width, isAccessibilitySize: false) == 2)
        }
        #expect(SceneGridLayout.columnCount(width: 0, isAccessibilitySize: false) == 2, "before it's measured")
    }

    @Test func moreWhereThereIsRoom() {
        #expect(SceneGridLayout.columnCount(width: 636, isAccessibilitySize: false) == 3)
    }

    @Test func oneColumnAtAccessibilitySizes() {
        #expect(SceneGridLayout.columnCount(width: 362, isAccessibilitySize: true) == 1)
    }

    @Test func postersKeepTheirShape() {
        #expect(SceneGridLayout.cardHeight(width: 362, columns: 2, isAccessibilitySize: false) == 214)
        #expect(SceneGridLayout.cardHeight(width: 0, columns: 2, isAccessibilitySize: false) > 0)
    }
}

struct CenteredFlowTests {

    @Test func staysOnOneRowWhenItFits() {
        #expect(CenteredFlow.rows(widths: [100, 100, 100], available: 316, spacing: 8) == [0..<3])
    }

    @Test func wrapsWhatDoesNotFit() {
        #expect(CenteredFlow.rows(widths: [150, 100, 100], available: 300, spacing: 8) == [0..<2, 2..<3])
    }

    @Test func anOversizedChildGetsItsOwnRow() {
        #expect(CenteredFlow.rows(widths: [400, 50], available: 300, spacing: 8) == [0..<1, 1..<2])
        #expect(CenteredFlow.rows(widths: [], available: 300, spacing: 8).isEmpty)
    }
}

@MainActor
struct LayerControlsTests {

    @Test func onlySoundsWithSettingsUnfold() {
        #expect(LayerControls(.pureTone) == .tone)
        #expect(LayerControls(.drone) == .tone)
        #expect(LayerControls(.binauralBeats) == .beat)
        #expect(LayerControls(.isochronicTones) == .beat)
        #expect(LayerControls(.monauralBeats) == .beat)
        #expect(LayerControls(.speechMasking) == .masking)
        #expect(LayerControls(.brownNoise) == .none)
        #expect(LayerControls(.sampleAsset) == .none)
    }
}

@MainActor
struct RandomMixCardTests {

    @Test func itsSeaBorrowsFromFourMoods() {
        for isDark in [true, false] {
            let waves = RandomMixCard.state(isDark: isDark).palette.waves
            #expect(waves.count == 4)
            let moods = SeascapeMood.allCases.filter { mood in
                let own = SeascapePalette.palette(for: mood, isDark: isDark).waves
                return waves.contains { own.contains($0) }
            }
            #expect(moods.count == 4)
        }
    }
}
#endif
