import HousekeepingCore
import os
import SwiftUI

/// The interface's colours. Every one adapts to the light or dark appearance of the view it is drawn in; the values
/// are in `PaletteTokens`, where a test measures their contrast. Zero purple, zero orange, zero gold: each module
/// takes a different cool tone (bright cyan, green-teal, pale ice) instead.
///
/// The names come from the original dark design. `cream` is the primary ink: white in the dark, dark teal in the light.
enum Palette {
    static let backgroundTop = Color(PaletteTokens.backgroundTop)
    static let backgroundBottom = Color(PaletteTokens.backgroundBottom)
    /// The window gradient's far corner and the menu-bar backdrop's middle.
    static let backgroundDeep = Color(PaletteTokens.backgroundDeep)
    /// Wells, tracks and insets; the menu-bar backdrop's foot.
    static let backgroundInk = Color(PaletteTokens.backgroundInk)
    /// The translucent body of a card or bar, under its glass.
    static let surface = Color(PaletteTokens.surface)
    /// Landing-page vibrant teal for highlights and companion surfaces.
    static let pool = Color(PaletteTokens.pool)
    /// Primary action colour on controls: clean, rich teal.
    static let freeAction = Color(PaletteTokens.freeAction)
    /// Legacy name for `turquoise`.
    static let vermilion = turquoise
    static let scanHighlight = Color(PaletteTokens.scanHighlight)
    /// The cyan attention tone: selection, progress and working states.
    static let accentCyan = Color(PaletteTokens.accentCyan)
    /// Legacy name for `accentCyan` (it was amber before the palette turned cyan). Use `accentCyan` in new code.
    static let amber = accentCyan
    static let peach = Color(PaletteTokens.peach)
    static let turquoise = Color(PaletteTokens.turquoise)
    /// The warm key light on sculpted icons. A light source, so it is the same in both appearances; never text.
    static let champagne = Color(hex: 0xF4EFE6)
    static let sunset = Color(PaletteTokens.sunset)

    static let mint = Color(PaletteTokens.mint)
    static let cream = Color(PaletteTokens.cream)

    // Restrained per-workspace accents. They are edition-safe (no Pro prefix) so Free and Pro
    // share the same visual vocabulary: turquoise/mint for Home and Reclaim, lagoon blue for the
    // storage map, blue-violet for developer tools, glacier cyan for the timeline, and a
    // violet-teal blend for automation.
    static let lagoon = Color(PaletteTokens.lagoon)
    static let developer = Color(PaletteTokens.developer)
    static let glacier = Color(PaletteTokens.glacier)
    static let automation = Color(PaletteTokens.automation)

    // Mid teals for decoration (icon tiles, washes). They sit between both appearances and are never text.
    static let auroraCoral = Color(hex: 0x2A7B78)
    static let auroraTeal = Color(hex: 0x206E6C)
    static let auroraWarm = Color(hex: 0x3A8D88)
    /// Opaque text colours keep nested panels from compounding label transparency.
    static let secondary = Color(PaletteTokens.secondary)
    static let tertiary = Color(PaletteTokens.tertiary)
    static let panel = Color(PaletteTokens.panel)
    static let panelStrong = Color(PaletteTokens.panelStrong)
    static let stroke = Color(PaletteTokens.stroke)
    static let hairline = Color(PaletteTokens.hairline)
    static let hover = Color(PaletteTokens.hover)
    static let hoverStrong = Color(PaletteTokens.hoverStrong)
    static let sheet = Color(ColourToken(
        PaletteTokens.backgroundBottom.dark, light: PaletteTokens.backgroundBottom.light,
        alpha: GlassSupport.isLiquid ? PaletteTokens.sheetAlpha.dark : 1,
        lightAlpha: GlassSupport.isLiquid ? PaletteTokens.sheetAlpha.light : 1))
    static let warning = Color(PaletteTokens.warning)
    static let critical = Color(PaletteTokens.critical)
    /// Live figures: consistent per-metric hues across Home, Resource Monitor, and Menu Bar.
    static let cpu = accentCyan
    static let gpu = pool
    static let battery = mint
    static let download = pool
    static let upload = peach
    static let trash = mint
    /// Ink on a solid accent fill: near-black on the vivid dark accents, white on the deep light ones.
    static let onAccent = Color(PaletteTokens.onAccent)

    // Light and depth on glass and sculpted objects.
    static let gloss = Color(PaletteTokens.gloss)
    static let glossShade = Color(PaletteTokens.glossShade)
    static let shadow = Color(PaletteTokens.shadow)
    static let sculptureShade = Color(PaletteTokens.sculptureShade)

    // Semantic colours for shared components. Each classification also has its own symbol and text.
    static let textPrimary = cream
    static let textSecondary = secondary
    static let textTertiary = tertiary
    static let success = mint
    static let classificationRecommended = mint
    static let classificationReview = warning
    static let classificationAdvanced = pool
    static let classificationProtected = tertiary
    /// Disabled control labels. Kept readable enough to show which action is unavailable.
    static let disabledInk = Color(PaletteTokens.disabledInk)
    static let disabledFill = panelStrong

    /// The window backdrop's upper and middle colours.
    static let backdropTop = Color(PaletteTokens.backdropTop)
    static let backdropMiddle = Color(PaletteTokens.backdropMiddle)

    static var background: LinearGradient {
        LinearGradient(colors: [backgroundTop, backgroundBottom], startPoint: .top, endPoint: .bottom)
    }
}

/// A section's light: the colours of the three lights that drift behind it (`AuroraBackdrop`).
struct WorkspaceAtmosphere: Equatable {
    let primary: Color
    let secondary: Color
    let edge: Color

    init(_ tokens: AtmosphereTokens) {
        primary = Color(tokens.primary)
        secondary = Color(tokens.secondary)
        edge = Color(tokens.edge)
    }

    static let home = WorkspaceAtmosphere(.home)
    static let utilities = WorkspaceAtmosphere(.utilities)
    static let history = WorkspaceAtmosphere(.history)
    static let settings = WorkspaceAtmosphere(.settings)

    static let lagoon = WorkspaceAtmosphere(.lagoon)
    static let developer = WorkspaceAtmosphere(.developer)
    static let timeline = WorkspaceAtmosphere(.timeline)
    static let automation = WorkspaceAtmosphere(.automation)

    private static let modules = Dictionary(uniqueKeysWithValues: ModuleID.allCases.map { ($0, WorkspaceAtmosphere(.of($0))) })

    static func of(_ module: ModuleID) -> WorkspaceAtmosphere { modules[module] ?? .home }
}

extension Color {
    /// A colour that follows the appearance it is drawn in, in SwiftUI and (through `NSColor(_:)`) in AppKit.
    init(_ token: ColourToken) {
        let dark = NSColor(hex: token.dark, alpha: token.darkAlpha), light = NSColor(hex: token.light, alpha: token.lightAlpha)
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

extension NSColor {
    fileprivate convenience init(hex: UInt32, alpha: Double) {
        self.init(srgbRed: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    /// A fixed colour, the same in both appearances. Only for artwork; the interface uses `Palette`.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Per-module presentation: label, icon, accent colour and landing copy.
struct ModuleStyle {
    let title: String
    let symbol: String
    let accent: Color
    let claim: String
    let features: [(symbol: String, text: String)]
    let isAvailable: Bool

    static func of(_ module: ModuleID) -> ModuleStyle {
        switch module {
        case .smartCare:
            ModuleStyle(title: "System Overview", symbol: "sparkles", accent: Palette.accentCyan,
                        claim: "One button checks everything you've enabled.",
                        features: [("checklist", "Runs your chosen modules together"),
                                   ("checkmark.shield", "Preselects only what's safe")],
                        isAvailable: true)
        case .cleanup:
            ModuleStyle(title: "Reclaim", symbol: "leaf", accent: Color(PaletteTokens.reclaim),
                        claim: "Free space from junk that's safe to remove.",
                        features: [("archivebox", "Caches and logs that apps rebuild on their own"),
                                   ("paperclip", "Mail downloads and device backups to review"),
                                   ("hammer", "Build data and package caches from developer tools"),
                                   ("cpu", "Local AI models and AI app caches"),
                                   ("arrow.uturn.backward.circle", "Everything goes to the \(TrashWording.name), with Undo")],
                        isAvailable: true)
        case .protection:
            ModuleStyle(title: "Privacy & Integrity", symbol: "shield.lefthalf.filled", accent: Color(PaletteTokens.privacy),
                        claim: "Clear privacy traces and check which apps hold sensitive permissions.",
                        features: [("safari", "Browser history, cookies and recent items"),
                                   ("wifi", "Saved Wi-Fi networks, open and secure"),
                                   ("lock.shield", "Apps with Full Disk Access, Accessibility and more")],
                        isAvailable: true)
        case .performance:
            ModuleStyle(title: "Resource Monitor", symbol: "gauge.with.dots.needle.33percent", accent: Palette.peach,
                        claim: "Run maintenance and decide what starts with your Mac.",
                        features: [("wrench.and.screwdriver", "Maintenance tasks with clear explanations"),
                                   ("power", "Login and background items"),
                                   ("exclamationmark.shield", "Unsigned background items are flagged")],
                        isAvailable: true)
        case .applications:
            ModuleStyle(title: "App Manager", symbol: "square.grid.2x2", accent: Palette.sunset,
                        claim: "Uninstall apps completely and find what they left behind.",
                        features: [("trash.square", "Apps with all their support files"),
                                   ("arrow.down.app", "Available updates, linked to the source"),
                                   ("puzzlepiece.extension", "Leftovers of removed apps and old installers"),
                                   ("arrow.uturn.backward.circle", "Everything goes to the \(TrashWording.name), with Undo")],
                        isAvailable: true)
        case .myClutter:
            ModuleStyle(title: "File Explorer", symbol: "doc.on.doc", accent: Palette.scanHighlight,
                        claim: "Find big, old, duplicate and similar files you forgot about.",
                        features: [("doc.badge.clock", "Large files, and when you last opened them"),
                                   ("square.on.square", "Exact duplicates, always keeping one copy"),
                                   ("photo.on.rectangle.angled", "Pictures that look nearly the same"),
                                   ("arrow.down.circle", "Downloads, by the site or app they came from")],
                        isAvailable: true)
        case .spaceLens:
            ModuleStyle(title: "Storage Atlas", symbol: "square.stack.3d.up", accent: Color(PaletteTokens.atlas),
                        claim: "See what's taking space, folder by folder.",
                        features: [("map", "A map of any disk or folder"),
                                   ("list.bullet.indent", "Sorted list with sizes"),
                                   ("lock", "System folders shown, never selectable"),
                                   ("arrow.uturn.backward.circle", "Everything goes to the \(TrashWording.name), with Undo")],
                        isAvailable: true)
        }
    }
}

extension ModuleStyle {
    /// Short feature pills for a landing page (design v2: less text). Modules without their own list show their
    /// features until phase 2 shortens them.
    static func pills(of module: ModuleID) -> [(symbol: String, text: String)] {
        switch module {
        case .cleanup:
            [("archivebox", "Caches & logs"), ("globe", "App caches"), ("hammer", "Developer junk"),
             ("cpu", "AI models"), ("arrow.uturn.backward.circle", "Undo from the \(TrashWording.name)")]
        case .smartCare:
            [("checklist", "Modules you enable"), ("checkmark.seal", "Recommended only")]
        case .myClutter:
            [("doc.on.doc", "Duplicates"), ("photo.on.rectangle.angled", "Similar photos"),
             ("doc.badge.clock", "Large & old files")]
        case .spaceLens:
            [("map", "Folder map"), ("lock", "Protected areas"), ("arrow.uturn.backward.circle", "Undo from the \(TrashWording.name)")]
        case .applications:
            [("trash.square", "Complete uninstall"), ("arrow.down.app", "Updates"), ("puzzlepiece.extension", "Leftovers")]
        case .performance:
            [("wrench.and.screwdriver", "Maintenance"), ("power", "Login items"),
             ("exclamationmark.shield", "Unsigned items flagged")]
        case .protection:
            [("safari", "Browser traces"), ("wifi", "Saved networks"), ("lock.shield", "Permissions")]
        }
    }
}

enum Format {
    /// One formatter (M26 P16): the class method allocated one per call, per row. Every caller is on
    /// the main thread (one, `SmartCareScanningView.valueText`, isn't statically isolated), so an unfair lock keeps
    /// it safe for a few nanoseconds instead of an actor hop.
    private static let byteFormatter = OSAllocatedUnfairLock(uncheckedState: {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }())

    static func bytes(_ value: Int64) -> String {
        byteFormatter.withLock { $0.string(fromByteCount: value) }
    }

    static func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }

    static func date(_ date: Date?) -> String {
        guard let date else { return "" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    /// Path with the home folder shown as ~.
    static func path(_ path: String, roots: Roots) -> String {
        let home = roots.home.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

/// VoiceOver hears nothing when a screen swaps under its focus; these say what just finished (M22 VO-1).
@MainActor enum Announce {
    static func post(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    static func scanned(_ result: ModuleResult) {
        let found = result.allItems.isEmpty ? "nothing found" : "\(Format.bytes(result.totalSize)) found"
        if result.wasCancelled {
            post("Scan stopped, \(found)")
        } else {
            post(result.isPartial ? "Results ready, still measuring: \(found)" : "Scan finished, \(found)")
        }
    }

    static func moved(_ outcome: TrashOutcome) {
        post("Moved \(Format.items(outcome.moved.count)) to the \(TrashWording.name)"
             + (outcome.failures.isEmpty ? "" : ", \(outcome.failures.count) couldn't be moved"))
    }

    static func putBack(_ undo: UndoOutcome) {
        post("Put back \(Format.items(undo.restored.count))"
             + (undo.failures.isEmpty ? "" : ", \(undo.failures.count) couldn't be put back"))
    }
}
