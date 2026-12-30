import CoreGraphics
import Foundation
import Testing
@testable import HousekeepingCore

/// WCAG contrast of every text and accent colour on the surfaces it is drawn on, in both appearances.
@Suite("Palette contrast")
struct PaletteContrastTests {
    enum Appearance: String, CaseIterable { case dark, light }

    struct RGB {
        var r, g, b: Double

        func under(_ top: RGB, _ alpha: Double) -> RGB {
            RGB(r: top.r * alpha + r * (1 - alpha), g: top.g * alpha + g * (1 - alpha), b: top.b * alpha + b * (1 - alpha))
        }

        var luminance: Double {
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func contrast(_ other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    typealias T = PaletteTokens
    private static let ink = [("cream", T.cream), ("secondary", T.secondary), ("tertiary", T.tertiary)]
    private static let accents = [
        ("pool", T.pool), ("freeAction", T.freeAction), ("turquoise", T.turquoise), ("accentCyan", T.accentCyan),
        ("peach", T.peach), ("sunset", T.sunset), ("mint", T.mint), ("lagoon", T.lagoon), ("developer", T.developer),
        ("glacier", T.glacier), ("automation", T.automation), ("warning", T.warning), ("critical", T.critical),
        ("scanHighlight", T.scanHighlight), ("reclaim", T.reclaim), ("privacy", T.privacy), ("atlas", T.atlas),
    ]

    private static func rgb(_ token: ColourToken, _ appearance: Appearance) -> RGB {
        let hex = appearance == .dark ? token.dark : token.light
        return RGB(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    private static func alpha(_ token: ColourToken, _ appearance: Appearance) -> Double {
        appearance == .dark ? token.darkAlpha : token.lightAlpha
    }

    /// The backdrop where it is hardest to read on: any section, any place in the window, every light at its nearest.
    private static func hardestBackdrop(_ appearance: Appearance) -> RGB {
        let peak = appearance == .dark ? AtmosphereTokens.peak.dark : AtmosphereTokens.peak.light
        var hardest: RGB?
        for size in [CGSize(width: 980, height: 640), CGSize(width: 1120, height: 720), CGSize(width: 2400, height: 1300)] {
            for x in stride(from: 0.0, through: 1, by: 0.05) {
                for y in stride(from: 0.0, through: 1, by: 0.05) {
                    let strengths = AuroraLight.all.map { $0.brightest(at: CGPoint(x: x, y: y), in: size) }
                    for section in AtmosphereTokens.all {
                        for base in [T.backdropTop, T.backdropMiddle, T.backgroundDeep] {
                            var colour = rgb(base, appearance)
                            for (light, strength) in zip(AuroraLight.all, strengths) {
                                let hue = switch light.hue {
                                case .primary: section.primary
                                case .secondary: section.secondary
                                case .edge: section.edge
                                }
                                colour = colour.under(rgb(hue, appearance), peak * strength)
                            }
                            let harder = hardest.map {
                                appearance == .dark ? colour.luminance > $0.luminance : colour.luminance < $0.luminance
                            } ?? true
                            if harder { hardest = colour }
                        }
                    }
                }
            }
        }
        return hardest!
    }

    private static let hardestBackdrops = Dictionary(uniqueKeysWithValues: Appearance.allCases.map { ($0, hardestBackdrop($0)) })

    /// Every surface text sits on. `controls` leaves out the bare backdrop, where chips and selections don't occur.
    private static func surfaces(_ appearance: Appearance) -> (all: [(String, RGB)], controls: [(String, RGB)]) {
        let backdrop = hardestBackdrops[appearance]!
        let window = appearance == .dark ? RGB(r: 0.12, g: 0.12, b: 0.12) : RGB(r: 0.92, g: 0.92, b: 0.92)
        let bottom = rgb(T.backgroundBottom, appearance)
        let card = backdrop.under(rgb(T.surface, appearance), alpha(T.surface, appearance))
        let controls = [
            ("card", card),
            ("well", card.under(rgb(T.backgroundInk, appearance), T.wellAlpha)),
            ("panel on card", card.under(rgb(T.panel, appearance), alpha(T.panel, appearance))),
            ("sheet", window.under(bottom, appearance == .dark ? T.sheetAlpha.dark : T.sheetAlpha.light)),
            ("opaque", bottom), ("opaque well", rgb(T.backgroundInk, appearance)),
            ("pinned header", rgb(T.backgroundTop, appearance)),
        ]
        return ([("backdrop", backdrop)] + controls, controls)
    }

    @Test(arguments: Appearance.allCases)
    func textIsReadableOnEverySurface(_ appearance: Appearance) {
        for (name, token) in Self.ink + Self.accents {
            for (surface, colour) in Self.surfaces(appearance).all {
                let ratio = Self.rgb(token, appearance).contrast(colour)
                #expect(ratio >= 4.5, "\(appearance) \(name) on \(surface): \(ratio)")
            }
        }
    }

    @Test(arguments: Appearance.allCases)
    func accentTextIsReadableOnItsOwnChip(_ appearance: Appearance) {
        for (name, token) in Self.accents + [("secondary", T.secondary), ("tertiary", T.tertiary)] {
            let text = Self.rgb(token, appearance)
            for (surface, colour) in Self.surfaces(appearance).controls {
                let ratio = text.contrast(colour.under(text, 0.12))
                #expect(ratio >= 4.5, "\(appearance) \(name) chip on \(surface): \(ratio)")
            }
        }
    }

    @Test(arguments: Appearance.allCases)
    func inkIsReadableOnSelectionsAndFills(_ appearance: Appearance) {
        let ink = Self.rgb(T.cream, appearance), onAccent = Self.rgb(T.onAccent, appearance)
        for (name, token) in Self.accents {
            let accent = Self.rgb(token, appearance)
            #expect(onAccent.contrast(accent) >= 4.5, "\(appearance) onAccent on \(name)")
            for (surface, colour) in Self.surfaces(appearance).controls {
                #expect(ink.contrast(colour.under(accent, 0.28)) >= 4.5, "\(appearance) ink on \(name) selection, \(surface)")
                // A prominent pill thins to 92 % at its foot.
                #expect(onAccent.contrast(colour.under(accent, 0.92)) >= 4.5, "\(appearance) onAccent on \(name) pill, \(surface)")
            }
        }
    }

    @Test(arguments: Appearance.allCases)
    func disabledTextStaysLegible(_ appearance: Appearance) {
        let ink = Self.rgb(T.disabledInk, appearance)
        for (surface, colour) in Self.surfaces(appearance).all {
            let fill = colour.under(Self.rgb(T.panelStrong, appearance), Self.alpha(T.panelStrong, appearance))
            let ratio = fill.under(ink, Self.alpha(T.disabledInk, appearance)).contrast(fill)
            #expect(ratio >= 3, "\(appearance) disabled on \(surface): \(ratio)")
        }
    }

    /// The weakest ink and the weakest accent of each appearance.
    @Test(arguments: Appearance.allCases)
    func theWeakestPairs(_ appearance: Appearance) {
        for (group, tokens) in [("ink", Self.ink), ("accent", Self.accents)] {
            let pairs = tokens.flatMap { name, token in
                Self.surfaces(appearance).all.map { (name + " on " + $0.0, Self.rgb(token, appearance).contrast($0.1)) }
            }
            let weakest = pairs.min { $0.1 < $1.1 }!
            print("contrast \(appearance) \(group): \(weakest.0) \((weakest.1 * 100).rounded() / 100)")
            #expect(weakest.1 >= 4.5)
        }
    }
}
