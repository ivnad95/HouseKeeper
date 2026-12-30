/// One colour of the interface in both appearances, as sRGB.
public struct ColourToken: Equatable, Sendable {
    public let dark: UInt32
    public let light: UInt32
    public let darkAlpha: Double
    public let lightAlpha: Double

    public init(_ dark: UInt32, light: UInt32, alpha darkAlpha: Double = 1, lightAlpha: Double? = nil) {
        self.dark = dark
        self.light = light
        self.darkAlpha = darkAlpha
        self.lightAlpha = lightAlpha ?? darkAlpha
    }
}

/// The values behind the app's `Palette`. They live here so `PaletteContrastTests` can measure every one of them.
///
/// Dark is smoked slate-teal with vivid teal, cyan and mint. Light is its own design, not an inversion: near-white
/// surfaces with a breath of teal, dark teal ink, and accents deep enough to be read as text.
public enum PaletteTokens {
    // Backgrounds
    public static let backdropTop = ColourToken(0x101F25, light: 0xF4FBFA)
    public static let backdropMiddle = ColourToken(0x0B171E, light: 0xEAF6F4)
    public static let backgroundDeep = ColourToken(0x0F1C1E, light: 0xDFF0EE)
    public static let backgroundTop = ColourToken(0x112829, light: 0xF1FAF8)
    public static let backgroundBottom = ColourToken(0x091B1D, light: 0xF7FCFB)
    /// Wells and tracks set into a surface.
    public static let backgroundInk = ColourToken(0x0A1415, light: 0xE2F1EF)
    /// A card's body, over the window's backdrop.
    public static let surface = ColourToken(0x0A1415, light: 0xFFFFFF, alpha: 0.76, lightAlpha: 0.66)
    public static let sheetAlpha = (dark: 0.58, light: 0.86)
    public static let wellAlpha = 0.45

    // Ink
    public static let cream = ColourToken(0xFFFFFF, light: 0x0F2B2D)
    public static let secondary = ColourToken(0xE1EFEE, light: 0x2E4B4B)
    public static let tertiary = ColourToken(0xBCD3D2, light: 0x456160)
    /// On a solid accent fill.
    public static let onAccent = ColourToken(0x081515, light: 0xFFFFFF)

    // Accents. All of them are used as text somewhere.
    public static let pool = ColourToken(0x53E9D3, light: 0x08685E)
    public static let freeAction = ColourToken(0x48E2CA, light: 0x086A5F)
    public static let turquoise = ColourToken(0x38C9C0, light: 0x0A6766)
    public static let accentCyan = ColourToken(0x5FC3D6, light: 0x0E627A)
    public static let peach = ColourToken(0x7CE7FF, light: 0x07608A)
    public static let sunset = ColourToken(0x4FD1A5, light: 0x0E6A48)
    public static let mint = ColourToken(0x6CC4A1, light: 0x17694B)
    public static let glacier = ColourToken(0x7CE7E8, light: 0x0E666D)
    public static let scanHighlight = ColourToken(0xE0FBF8, light: 0x17636B)
    public static let warning = ColourToken(0xF5B55D, light: 0x7C4D00)
    // Lifted a little in the dark: the earlier values fell below 4.5:1 on the lit backdrop.
    public static let lagoon = ColourToken(0x5FB6DE, light: 0x175F8A)
    public static let developer = ColourToken(0xA9ABF4, light: 0x4A4BB0)
    public static let automation = ColourToken(0x9FADF0, light: 0x4152A8)
    public static let critical = ColourToken(0xFA8B78, light: 0xA83220)
    // Module accents without another role.
    public static let reclaim = ColourToken(0x91C9B0, light: 0x24684D)
    public static let privacy = ColourToken(0x8EB7AB, light: 0x35655A)
    public static let atlas = ColourToken(0x8ABDB3, light: 0x286660)

    // Fills and lines, from the ink. Dark ink weighs more on white than white does on black, so light needs less.
    public static let panel = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.078, lightAlpha: 0.055)
    public static let panelStrong = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.13, lightAlpha: 0.10)
    public static let stroke = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.32, lightAlpha: 0.28)
    public static let hairline = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.20, lightAlpha: 0.15)
    public static let hover = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.10, lightAlpha: 0.065)
    public static let hoverStrong = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.18, lightAlpha: 0.12)
    /// Text on a control that can't be used now (exempt from the contrast rule, kept at 3:1).
    public static let disabledInk = ColourToken(0xFFFFFF, light: 0x0F2B2D, alpha: 0.55, lightAlpha: 0.62)

    // Light on glass
    /// The lit edge and sheen.
    public static let gloss = ColourToken(0xFFFFFF, light: 0xFFFFFF)
    /// The edge where light leaves.
    public static let glossShade = ColourToken(0x000000, light: 0x0F4A4B, alpha: 1, lightAlpha: 0.55)
    public static let shadow = ColourToken(0x000000, light: 0x0E4345, alpha: 1, lightAlpha: 0.55)
    /// The dark foot of a sculpted object with a white glyph on it.
    public static let sculptureShade = ColourToken(0x0A1415, light: 0x134F50)
}

/// The three lights behind a section. In the dark they are deep hues, in the light pale ones; either way the text
/// colours above stay readable where two of them overlap.
public struct AtmosphereTokens: Equatable, Sendable {
    /// A light's opacity at its centre.
    public static let peak = (dark: 0.26, light: 0.62)

    public let primary: ColourToken
    public let secondary: ColourToken
    public let edge: ColourToken

    private init(_ primary: (UInt32, UInt32), _ secondary: (UInt32, UInt32), _ edge: (UInt32, UInt32)) {
        self.primary = ColourToken(primary.0, light: primary.1)
        self.secondary = ColourToken(secondary.0, light: secondary.1)
        self.edge = ColourToken(edge.0, light: edge.1)
    }

    public static let home = Self((0x27827E, 0x9FE8DD), (0x1F7F9A, 0xAEE3F7), (0x2F846B, 0xC3F3DC))
    public static let utilities = Self((0x1C8574, 0xA2EBDD), (0x2C7F86, 0xBFE9EC), (0x3F8170, 0xD2F5E0))
    public static let history = Self((0x358363, 0xB5EDCF), (0x28827D, 0xB6EAE5), (0x587D6A, 0xDDF5DC))
    public static let settings = Self((0x2E808C, 0xB3E2E8), (0x2A6C80, 0xC2DDEB), (0x3D7E83, 0xCDEFEA))
    public static let lagoon = Self((0x2A78A8, 0xB0D8F7), (0x268285, 0xB1E9E8), (0x407C8E, 0xC6E8FA))
    public static let developer = Self((0x5A5CC0, 0xD2D3FB), (0x298285, 0xB1E9E8), (0x407C8E, 0xC6E8FA))
    public static let timeline = Self((0x268285, 0xB1E9E8), (0x2A78A8, 0xB0D8F7), (0x587D6A, 0xDDF5DC))
    public static let automation = Self((0x4F62B8, 0xCCD5FA), (0x24837E, 0xABEBE3), (0x428268, 0xD2F5E0))
    static let smartCare = Self((0x267E9E, 0xA5E0F8), (0x24837E, 0xABEBE3), (0x2F8378, 0xC9F5EA))
    static let cleanup = Self((0x318365, 0xB0EDCB), (0x22837A, 0xA8E8DD), (0x428268, 0xDFF7D9))
    static let myClutter = Self((0x377BA7, 0xB9E0F8), (0x288467, 0xB5EDD2), (0x587989, 0xDDEFFA))
    static let performance = Self((0x198383, 0x9CE9EA), (0x257DAC, 0xB2DCF8), (0x338080, 0xBDF5F0))
    static let applications = Self((0x26837F, 0xA6E8E4), (0x4E6FB0, 0xCAD5FA), (0x3B7E87, 0xBDECF5))
    static let protection = Self((0x2D836A, 0xA9E6CD), (0x1F6B74, 0xB8E0E6), (0x328272, 0xC4F2E6))

    public static func of(_ module: ModuleID) -> Self {
        switch module {
        case .smartCare: smartCare
        case .spaceLens: lagoon
        case .cleanup: cleanup
        case .myClutter: myClutter
        case .performance: performance
        case .applications: applications
        case .protection: protection
        }
    }

    static let all = [home, utilities, history, settings, lagoon, developer, timeline, automation, smartCare, cleanup,
                      myClutter, performance, applications, protection]
}
