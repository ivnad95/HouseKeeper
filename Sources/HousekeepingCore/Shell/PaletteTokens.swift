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
/// Dark is the house look and the default: deep teal running through ink into slate blue, with vivid teal, cyan and
/// mint. Light is its own design, not an inversion: neutral porcelain, dark teal ink, and accents deep enough to be
/// read as text.
public enum PaletteTokens {
    // Backgrounds
    public static let backdropTop = ColourToken(0x143437, light: 0xF8FAFA)
    public static let backdropMiddle = ColourToken(0x0C2127, light: 0xF2F5F6)
    public static let backgroundDeep = ColourToken(0x142D39, light: 0xE9EDEF)
    public static let backgroundTop = ColourToken(0x12292D, light: 0xF5F7F8)
    public static let backgroundBottom = ColourToken(0x0A1B1F, light: 0xFAFBFB)
    /// Wells and tracks set into a surface.
    public static let backgroundInk = ColourToken(0x0A1618, light: 0xE8EDEE)
    /// A card's body, over the window's backdrop.
    public static let surface = ColourToken(0x0B191D, light: 0xFFFFFF, alpha: 0.68, lightAlpha: 0.72)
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
    public static let turquoise = ColourToken(0x4AD4CA, light: 0x0A6766)
    public static let accentCyan = ColourToken(0x74CFE1, light: 0x0E627A)
    public static let peach = ColourToken(0x7CE7FF, light: 0x07608A)
    public static let sunset = ColourToken(0x5FD9AF, light: 0x0E6A48)
    public static let mint = ColourToken(0x7AD0AE, light: 0x17694B)
    public static let glacier = ColourToken(0x7CE7E8, light: 0x0E666D)
    public static let scanHighlight = ColourToken(0xE0FBF8, light: 0x17636B)
    public static let warning = ColourToken(0xF5B55D, light: 0x7C4D00)
    // Lifted a little in the dark: the earlier values fell below 4.5:1 on the lit backdrop.
    public static let lagoon = ColourToken(0x84CBEC, light: 0x175F8A)
    public static let developer = ColourToken(0xBBBCF8, light: 0x4A4BB0)
    public static let automation = ColourToken(0xB2BDF6, light: 0x4152A8)
    public static let critical = ColourToken(0xFFB8A8, light: 0xA83220)
    // Module accents without another role.
    public static let reclaim = ColourToken(0x9DD2BA, light: 0x24684D)
    public static let privacy = ColourToken(0xA0C8BC, light: 0x35655A)
    public static let atlas = ColourToken(0x9ACAC0, light: 0x286660)

    // Fills and lines, from the ink. Dark ink weighs more on white than white does on black, so light needs less.
    public static let panel = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.078, lightAlpha: 0.055)
    public static let panelStrong = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.13, lightAlpha: 0.10)
    public static let stroke = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.32, lightAlpha: 0.28)
    public static let hairline = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.20, lightAlpha: 0.15)
    public static let hover = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.10, lightAlpha: 0.065)
    public static let hoverStrong = ColourToken(0xFFFFFF, light: 0x0F4A4B, alpha: 0.18, lightAlpha: 0.12)
    /// Text on a control that can't be used now (exempt from the contrast rule, kept at 3:1).
    public static let disabledInk = ColourToken(0xFFFFFF, light: 0x0F2B2D, alpha: 0.60, lightAlpha: 0.62)

    // Light on glass
    /// The lit edge and sheen.
    public static let gloss = ColourToken(0xFFFFFF, light: 0xFFFFFF)
    /// The edge where light leaves.
    public static let glossShade = ColourToken(0x000000, light: 0x0F4A4B, alpha: 1, lightAlpha: 0.55)
    public static let shadow = ColourToken(0x000000, light: 0x0E4345, alpha: 1, lightAlpha: 0.55)
    /// The dark foot of a sculpted object with a white glyph on it.
    public static let sculptureShade = ColourToken(0x0A1415, light: 0x134F50)
}

/// The three lights behind a section: teal, ocean and slate, each section leaning one way. In the dark they are deep
/// hues, in the light pale neutral ones; either way the text colours above stay readable where they overlap.
public struct AtmosphereTokens: Equatable, Sendable {
    /// A light's opacity at its centre.
    public static let peak = (dark: 0.30, light: 0.45)

    public let primary: ColourToken
    public let secondary: ColourToken
    public let edge: ColourToken

    private init(_ primary: (UInt32, UInt32), _ secondary: (UInt32, UInt32), _ edge: (UInt32, UInt32)) {
        self.primary = ColourToken(primary.0, light: primary.1)
        self.secondary = ColourToken(secondary.0, light: secondary.1)
        self.edge = ColourToken(edge.0, light: edge.1)
    }

    public static let home = Self((0x26807A, 0xC9DCDC), (0x216A85, 0xCDD9E3), (0x376882, 0xDCE4E3))
    public static let utilities = Self((0x23786F, 0xC8DDD8), (0x26718A, 0xCDDBE2), (0x356F78, 0xDBE5E3))
    public static let history = Self((0x2B7A62, 0xCADED4), (0x226F7D, 0xCBDBE0), (0x3A6A72, 0xDCE5E1))
    public static let settings = Self((0x276F80, 0xCBDADF), (0x2B6282, 0xCFD8E2), (0x2F7476, 0xDBE5E4))
    public static let lagoon = Self((0x256A96, 0xC8D7E5), (0x237578, 0xCADCDD), (0x376A82, 0xD9E2E8))
    public static let developer = Self((0x4C4FA6, 0xD6D7EA), (0x23707E, 0xCADBDF), (0x376882, 0xD9E2E8))
    public static let timeline = Self((0x237578, 0xCADCDD), (0x256A96, 0xC8D7E5), (0x3E7068, 0xDCE5E0))
    public static let automation = Self((0x4459A2, 0xD2D8EA), (0x237672, 0xCADDDB), (0x356C86, 0xD9E3E7))
    static let smartCare = Self((0x22708E, 0xC9DAE3), (0x25786F, 0xCADDD9), (0x31707A, 0xDAE4E4))
    static let cleanup = Self((0x2A7A60, 0xC9DED3), (0x22747A, 0xCADCDD), (0x35706A, 0xDCE6DF))
    static let myClutter = Self((0x2A6A92, 0xCAD8E4), (0x26765F, 0xCBDDD4), (0x3A6880, 0xDAE2E7))
    static let performance = Self((0x1F7478, 0xC8DCDD), (0x246A94, 0xCAD8E5), (0x2E7076, 0xD9E5E4))
    static let applications = Self((0x237672, 0xC9DDDB), (0x41609A, 0xD1D8E8), (0x31707C, 0xDAE4E6))
    static let protection = Self((0x27785F, 0xC9DDD4), (0x20687A, 0xCBDADF), (0x2D7268, 0xDAE5E1))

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
