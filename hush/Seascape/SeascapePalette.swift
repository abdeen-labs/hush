import SwiftUI

/// The place a mix sounds like. Decides the seascape's colors; the weather
/// in it (rain, embers, swell) comes from `SeascapeState`.
nonisolated enum SeascapeMood: String, CaseIterable, Sendable {
    /// The brand's own sage night. Noise, and anything without a place.
    case still
    case rain
    case ocean
    case storm
    case ember
    case dawn
    case dusk
    case aurora
}

/// An sRGB color as plain numbers, so palettes can be blended, animated,
/// handed to the shader, and tested.
nonisolated struct SeascapeRGB: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ hex: UInt32) {
        self.init(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

/// One mood in one appearance: a sky, a moon, and four waves back to front.
nonisolated struct SeascapePalette: Equatable, Sendable {
    var skyTop: SeascapeRGB
    var skyBottom: SeascapeRGB
    var glow: SeascapeRGB
    var moon: SeascapeRGB
    var waves: [SeascapeRGB]

    init(_ skyTop: UInt32, _ skyBottom: UInt32, glow: UInt32, moon: UInt32, waves: [UInt32]) {
        self.skyTop = SeascapeRGB(skyTop)
        self.skyBottom = SeascapeRGB(skyBottom)
        self.glow = SeascapeRGB(glow)
        self.moon = SeascapeRGB(moon)
        self.waves = waves.map { SeascapeRGB($0) }
    }

    static func palette(for mood: SeascapeMood, isDark: Bool) -> SeascapePalette {
        isDark ? dark(mood) : light(mood)
    }

    private static func dark(_ mood: SeascapeMood) -> SeascapePalette {
        switch mood {
        case .still:
            SeascapePalette(0x0B1210, 0x24312C, glow: 0x5A6054, moon: 0xEEE5D3, waves: [0x8FA69D, 0x4F6F64, 0x263B34, 0x101A17])
        case .rain:
            SeascapePalette(0x0A1018, 0x233243, glow: 0x50657A, moon: 0xDCE4EA, waves: [0x7F97AD, 0x456079, 0x213347, 0x0D1621])
        case .ocean:
            SeascapePalette(0x061319, 0x12383F, glow: 0x3F7472, moon: 0xF0EAD6, waves: [0x6FB0AC, 0x2F7378, 0x15404A, 0x081C23])
        case .storm:
            SeascapePalette(0x0C0C17, 0x2A2B45, glow: 0x5C5C86, moon: 0xD9D8E8, waves: [0x8585AC, 0x4B4C74, 0x272844, 0x10101E])
        case .ember:
            SeascapePalette(0x140B09, 0x43231A, glow: 0xA35A32, moon: 0xF6C98C, waves: [0xC07B53, 0x7F4431, 0x42231C, 0x1B0F0D])
        case .dawn:
            SeascapePalette(0x141626, 0x5A4152, glow: 0xC98A78, moon: 0xFBE3C8, waves: [0xC79A98, 0x74657F, 0x37405A, 0x151A28])
        case .dusk:
            SeascapePalette(0x120D18, 0x44293F, glow: 0xA0605F, moon: 0xF7DDB8, waves: [0xA87B8E, 0x64455F, 0x34243A, 0x150F1A])
        case .aurora:
            SeascapePalette(0x070B17, 0x172B45, glow: 0x3D8E86, moon: 0xE6F0EA, waves: [0x6A9FB0, 0x3A5C8A, 0x222F57, 0x0D1226])
        }
    }

    private static func light(_ mood: SeascapeMood) -> SeascapePalette {
        switch mood {
        case .still:
            SeascapePalette(0xF3F1E9, 0xDDE5DD, glow: 0xFFF9EA, moon: 0xFFFDF6, waves: [0xC2D3CA, 0xA5BDB1, 0xBFD0C6, 0xE0E8E1])
        case .rain:
            SeascapePalette(0xE9EDF1, 0xCFDAE4, glow: 0xF6F9FB, moon: 0xFFFFFF, waves: [0xB4C6D6, 0x98B0C5, 0xB9CAD9, 0xDCE5ED])
        case .ocean:
            SeascapePalette(0xEAF3F1, 0xC6E1DF, glow: 0xFFF8E6, moon: 0xFFFCF0, waves: [0xA5D0CC, 0x84BBBA, 0xAED3D1, 0xD8EAE8])
        case .storm:
            SeascapePalette(0xE8E8F0, 0xCBCBDE, glow: 0xF5F4FB, moon: 0xFFFFFF, waves: [0xB3B3CF, 0x9A9ABD, 0xBBBBD4, 0xDEDEEA])
        case .ember:
            SeascapePalette(0xFAEFE4, 0xF3D3B8, glow: 0xFFF1D8, moon: 0xFFF8E8, waves: [0xE9B793, 0xDB9E7A, 0xEBC4A8, 0xF7E4D6])
        case .dawn:
            SeascapePalette(0xF4EEF2, 0xF5D8CC, glow: 0xFFF3DF, moon: 0xFFFBF0, waves: [0xEBC2B8, 0xCFB2C2, 0xDCC9D6, 0xF1E6EC])
        case .dusk:
            SeascapePalette(0xF5ECEE, 0xEBCFD0, glow: 0xFFEFDC, moon: 0xFFFAEE, waves: [0xDDB5BD, 0xC8A0B2, 0xDABECB, 0xF1E3E9])
        case .aurora:
            SeascapePalette(0xEBF1F6, 0xCDE4E4, glow: 0xF2FFF8, moon: 0xFFFFFF, waves: [0xAED2D6, 0x9DB8D8, 0xBCCBE4, 0xE0E7F3])
        }
    }
}
