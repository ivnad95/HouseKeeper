import SwiftUI

// MARK: - Housekeeper Design System 1.0
//
// Use `TypeScale`, `Metrics`, `Palette` (Theme.swift), `Motion`, and `Glass` modifiers together.
// Classification labels: `CleaningTier` + `ClassificationChip`.
//
// - Typography: `TypeScale`, from `display` (40 pt) to `badge` (9 pt). Derive weights and monospaced
//   variants from an existing style. Use `.monospacedDigit()` for changing figures.
// - Spacing: `Metrics`, from `pair` (2 pt) to `stateInset` (40 pt); radii and sheet widths live there too.
// - Depth: `Elevation` through `View.elevated(_:)`.
// - Colour: `Palette`; semantic text, action and classification colours are listed in Theme.swift.
// - Surfaces: outer containers use `glassSurface`; rows and chips inside them use quiet fills.
// - Components: `PrimaryButtonStyle`, `SecondaryButtonStyle`, `DestructiveButtonStyle`, `LensQuietButtonStyle`,
//   `LinkButtonStyle`, `PillButtonStyle` (no glass: menu bar and panels), `PressScaleStyle`,
//   `Chip`, `Badge`, `ListRow`, and the shared empty, loading and error states.
// - Motion: `Motion.perform` for explicit changes and `View.motionAnimation` for implicit ones.

/// Design v2 type scale. Numbers always use `.monospacedDigit()` so they don't jitter while they roll.
/// Variants of a style (a bold caption, a monospaced caption) are `TypeScale.caption.weight(.bold)` and
/// `TypeScale.caption.monospaced()`, not new sizes (M23 step 5, M22 P2-20).
enum TypeScale {
    /// Hero numbers ("450.5 MB found").
    static let display = Font.system(size: 40, weight: .bold, design: .rounded)
    /// Page titles in `PageHeader` (reference scale: larger, tighter).
    static let page = Font.system(size: 34, weight: .semibold)
    static let title = Font.system(size: 24, weight: .semibold)
    /// A review column's heading.
    static let columnTitle = Font.system(size: 17, weight: .semibold)
    static let headline = Font.system(size: 15, weight: .semibold)
    /// The sentence under a title or a landing claim; also the glyph size on bar buttons.
    static let lead = Font.system(size: 15)
    /// The sentence under a summary number.
    static let subtitle = Font.system(size: 14)
    static let body = Font.system(size: 13)
    static let bodyEmphasis = Font.system(size: 13, weight: .medium)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    /// A row's name (owner, drive, section) and its secondary line.
    static let rowTitle = Font.system(size: 12.5, weight: .semibold)
    static let rowDetail = Font.system(size: 12.5, weight: .medium)
    /// Text on chips and pills.
    static let label = Font.system(size: 12, weight: .medium)
    /// Paths and other readouts that must not reflow.
    static let mono = Font.system(size: 12, design: .monospaced)
    static let caption = Font.system(size: 11)
    /// A close glyph or a count beside 11 pt text.
    static let captionStrong = Font.system(size: 11, weight: .semibold)
    /// The secondary line under a panel value or a sidebar row's figure.
    static let note = Font.system(size: 11.5)
    /// `SectionCaption` and chip text.
    static let micro = Font.system(size: 10.5, weight: .semibold)
    /// A figure's summary in muted ink (menu-bar panel, sidebar disk).
    static let footnote = Font.system(size: 10.5)
    /// Disclosure chevrons and sort glyphs.
    static let glyph = Font.system(size: 10, weight: .semibold)
    /// The smallest readouts: axis labels, percent ticks.
    static let fine = Font.system(size: 10)
    /// Counts and letters on the smallest badges (menu triggers, update pills).
    static let badge = Font.system(size: 9, weight: .bold)
    /// Values on stat tiles.
    static let statValue = Font.system(size: 28, weight: .semibold, design: .rounded)
    /// Figures on the menu-bar panel's vital cards.
    static let panelStat = Font.system(size: 17, weight: .bold, design: .rounded)
    /// The one big figure on a menu-bar card (memory, disk, clean total) and its "Reading…" placeholder.
    static let cardStat = Font.system(size: 24, weight: .bold, design: .rounded)
}

/// Design v2 spacing. The scale names the steps the app actually uses (M22 P2-20). Literals remain only
/// for drawn detail that isn't layout: hairlines, bezels, the inset of a fill inside its track.
enum Metrics {
    /// A title from its subtitle.
    static let pair: CGFloat = 2
    /// Inside a chip, vertically.
    static let tight: CGFloat = 4
    /// Inside a chip horizontally; a glyph from its label.
    static let inset: CGFloat = 6
    /// Items inside a row.
    static let compact: CGFloat = 8
    /// Controls in a group; a row's horizontal padding.
    static let control: CGFloat = 10
    /// Inside a panel.
    static let inner: CGFloat = 12
    /// Between cards.
    static let gap: CGFloat = 14
    /// Between sections.
    static let section: CGFloat = 16
    /// A column or list header's inset.
    static let header: CGFloat = 18
    /// Inside a card.
    static let card: CGFloat = 20
    /// Between blocks of a page; a sheet's padding.
    static let block: CGFloat = 24
    /// The title's offset in a centred state view (scanning, summary, undo).
    static let stateTop: CGFloat = 26
    static let page: CGFloat = 28
    /// The outer padding of a centred state view.
    static let stateInset: CGFloat = 40

    static let cardRadius: CGFloat = 26
    /// Glass surfaces (`glassSurface` default).
    static let glassRadius: CGFloat = 22
    /// Inner panels inside a card or sheet.
    static let panelRadius: CGFloat = 16
    /// A menu-bar panel row (action, live tab).
    static let panelRowRadius: CGFloat = 13
    static let rowRadius: CGFloat = 13
    static let rowHeight: CGFloat = 44

    /// Minimum pointer target for a small control.
    static let minimumTarget: CGFloat = 24
    /// The readable width of a message in an empty, loading or error state.
    static let stateMessageWidth: CGFloat = 440
    /// Menu-bar cards.
    static let companionRadius: CGFloat = 20

    /// A confirm sheet (M26 D1: one width for the seven sheets that had five).
    static let sheetWidth: CGFloat = 480
    /// A sheet with a list in it (Space Lens, Uninstall, Maintenance, Privacy).
    static let sheetWidthWide: CGFloat = 520
}

/// Depth ramp (M26 D1): every card, row, sheet and panel card takes its shadow and rim from one of three steps,
/// through `View.elevated(_:)`. The only `.shadow(` in the window and the menu-bar panel lives here.
enum Elevation {
    /// A card at rest inside the panel or a sheet; the menu-bar cards.
    case rest
    /// A glass card in the window.
    case raised
    /// A card under the pointer; a popover.
    case floating

    var shadowRadius: CGFloat {
        switch self { case .rest: 14; case .raised: 22; case .floating: 32 }
    }

    var shadowY: CGFloat {
        switch self { case .rest: 6; case .raised: 10; case .floating: 16 }
    }

    var shadowOpacity: Double {
        switch self { case .rest: 0.28; case .raised: 0.38; case .floating: 0.46 }
    }

    /// Thickness visible below a translucent surface. Kept small so controls still feel like glass, not plastic.
    var underlayOffset: CGFloat {
        switch self { case .rest: 1.5; case .raised: 2.5; case .floating: 3.5 }
    }

    /// The specular rim's strength at the top edge.
    var rimOpacity: Double {
        switch self { case .rest: 0.24; case .raised: 0.32; case .floating: 0.40 }
    }
}

extension View {
    /// The shadow of a depth step. `visible: false` keeps the pass but fades it (so hover can animate it in);
    /// `tint` colours it (the amber glow under a lit primary button).
    func elevated(_ level: Elevation, tint: Color = Palette.shadow, visible: Bool = true) -> some View {
        self.shadow(color: Palette.shadow.opacity(visible ? level.shadowOpacity * 0.55 : 0),
                    radius: level.shadowRadius * 0.16, y: level.shadowY * 0.18)
            .shadow(color: tint.opacity(visible ? level.shadowOpacity * 0.55 : 0),
                    radius: level.shadowRadius, y: level.shadowY)
    }

    /// Interactive elevation: lifts to `.floating` while hovered, with premium spring.
    func elevated(_ level: Elevation, isHovered: Bool, tint: Color = Palette.shadow) -> some View {
        let target = isHovered ? Elevation.floating : level
        return self
            .shadow(color: Palette.shadow.opacity(target.shadowOpacity * 0.55),
                    radius: target.shadowRadius * 0.16, y: target.shadowY * 0.18)
            .shadow(color: tint.opacity(target.shadowOpacity * 0.55),
                    radius: target.shadowRadius, y: target.shadowY)
            .motionAnimation(Motion.magneticSpring, value: isHovered)
    }
}

// Premium interaction modifiers (M26 premium pass)

/// Focus ring: 2px teal ring at 4pt offset, animates with magneticSpring.
struct FocusRing: ViewModifier {
    let accent: Color
    let isFocused: Bool
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(accent, lineWidth: isFocused ? 2 : 0)
                    .padding(-4)
                    .motionAnimation(Motion.magneticSpring, value: isFocused)
                    .allowsHitTesting(false)
            )
    }
}

/// Pressable scale: 0.985 on press with snappy spring.
struct PressableScale: ViewModifier {
    let isPressed: Bool
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? 0.985 : 1)
            .motionAnimation(Motion.press, value: isPressed)
    }
}

/// Magnetic hover: subtle position shift toward cursor (1–2px) on hover.
struct MagneticHover: ViewModifier {
    let isHovered: Bool
    let offset: CGSize
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(isHovered && !reduceMotion ? offset : .zero)
            .motionAnimation(Motion.magneticSpring, value: isHovered)
    }
}

extension View {
    func focusRing(_ accent: Color = Palette.freeAction, isFocused: Bool) -> some View {
        modifier(FocusRing(accent: accent, isFocused: isFocused))
    }

    func pressableScale(_ isPressed: Bool) -> some View {
        modifier(PressableScale(isPressed: isPressed))
    }

    func magneticHover(_ isHovered: Bool, offset: CGSize = CGSize(width: 1.5, height: 1.5)) -> some View {
        modifier(MagneticHover(isHovered: isHovered, offset: offset))
    }
}
