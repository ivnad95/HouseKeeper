import AppKit
import HousekeepingCore
import SwiftUI

/// Housekeeper's material system: Liquid Glass on macOS 26 and later, a frosted-material fallback on macOS 14–25.
/// Rules: glass for containers (sidebar, cards, panels, bars, buttons), quiet fills for rows inside them.
/// Glass never sits on glass: a surface inside another one (a button on a card) draws a quiet fill by itself, through
/// `\.onGlass`. Every container takes the same gloss (`GlassGloss`) on top, so the whole window is lit from one
/// direction instead of looking like a stack of frosted stickers.
enum GlassSupport {
#if HOUSEKEEPER_DEV
    /// Development builds: `HK_GLASS_FALLBACK=1` forces the macOS 14–25 look (to check it on a newer Mac).
    static let forceFallback = ProcessInfo.processInfo.environment["HK_GLASS_FALLBACK"] == "1"
    static let forceOpaque = ProcessInfo.processInfo.environment["HK_REDUCE_TRANSPARENCY"] == "1"
    static let forceHighContrast = ProcessInfo.processInfo.environment["HK_INCREASE_CONTRAST"] == "1"
#else
    static let forceOpaque = false
    static let forceHighContrast = false
#endif

    static var isLiquid: Bool {
#if HOUSEKEEPER_DEV
        if forceFallback { return false }
#endif
        if #available(macOS 26.0, *) { return true }
        return false
    }

    /// The rendering chosen for a surface. Accessibility settings take precedence over the operating system's material.
    enum Rendering: Equatable {
        case liquid, fallback, opaque, highContrast

        var isSolid: Bool { self == .opaque || self == .highContrast }
    }

    static func rendering(reduceTransparency: Bool, contrast: ColorSchemeContrast) -> Rendering {
        if contrast == .increased || forceHighContrast { return .highContrast }
        if reduceTransparency || forceOpaque { return .opaque }
        return isLiquid ? .liquid : .fallback
    }
}

extension EnvironmentValues {
    /// True inside a glass surface, where another one becomes a quiet fill.
    @Entry var onGlass = false
}

/// Reads the accessibility settings for every shared material.
@propertyWrapper
struct GlassRendering: DynamicProperty {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var wrappedValue: GlassSupport.Rendering {
        GlassSupport.rendering(reduceTransparency: reduceTransparency, contrast: contrast)
    }
}

/// A pinned section heading's background. Rows scroll underneath it, so it must keep the heading readable.
struct PinnedHeaderBackground: View {
    @GlassRendering private var rendering

    var body: some View {
        Group {
            if rendering.isSolid {
                Rectangle().fill(Palette.backgroundTop)
            } else {
                Rectangle().fill(.ultraThinMaterial)
                    .overlay(Palette.backgroundTop.opacity(0.75))
            }
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.92),
                                     .init(color: .black.opacity(0.0), location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }
}

private struct SheetChrome: ViewModifier {
    let width: SheetWidth
    @GlassRendering private var rendering

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        content
            .padding(Metrics.block)
            .frame(width: width.points)
            .background {
                shape.fill(rendering.isSolid ? Palette.backgroundBottom : Palette.sheet)
            }
            .overlay {
                Group {
                    if rendering == .highContrast {
                        shape.strokeBorder(Palette.cream.opacity(0.65), lineWidth: 1.5)
                    } else {
                        shape.strokeBorder(LinearGradient(colors: [Palette.cream.opacity(0.28), Palette.pool.opacity(0.10)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                }
                .allowsHitTesting(false)
            }
            .foregroundStyle(Palette.cream)
            // A sheet is its own window, even when a control on a card presents it.
            .environment(\.onGlass, false)
    }
}

extension View {
    /// A glass container with continuous corners, `raised` by default (M26 D1: the depth comes from `Elevation`).
    func glassSurface(cornerRadius: CGFloat = Metrics.glassRadius, tint: Color? = nil, interactive: Bool = false,
                      elevation: Elevation? = .raised) -> some View {
        modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                              tint: tint, interactive: interactive, elevation: elevation))
    }

    /// A glass capsule (buttons, chips that float, search fields).
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: Capsule(), tint: tint, interactive: interactive, elevation: nil))
    }

    /// A sculpted optical capsule with physical edge thickness and floating elevation.
    func sculptedCapsule(tint: Color? = nil, interactive: Bool = false, elevation: Elevation? = .rest) -> some View {
        modifier(GlassSurface(shape: Capsule(style: .continuous), tint: tint, interactive: interactive, elevation: elevation))
    }

    /// An asymmetric or organic-radius optical panel with prominent refractive rim.
    func opticalPanel(cornerRadius: CGFloat = Metrics.cardRadius, tint: Color? = nil,
                      elevation: Elevation? = .raised) -> some View {
        modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                              tint: tint, interactive: false, elevation: elevation))
    }

    /// A glass circle (badges, the Scan button).
    func glassCircle(tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassSurface(shape: Circle(), tint: tint, interactive: interactive, elevation: nil))
    }

    /// A confirm sheet's chrome: block padding, one of two widths, the teal backdrop, cream text.
    func sheetChrome(_ width: SheetWidth = .regular) -> some View {
        modifier(SheetChrome(width: width))
    }

    /// A quiet fill for a panel inside another glass container, avoiding glass on glass.
    func insetSurface(cornerRadius: CGFloat = Metrics.panelRadius, tint: Color? = nil) -> some View {
        modifier(InsetSurface(cornerRadius: cornerRadius, tint: tint))
    }
}

private struct InsetSurface: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    @GlassRendering private var rendering

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape.fill(rendering.isSolid ? Palette.backgroundInk : Palette.backgroundInk.opacity(PaletteTokens.wellAlpha))
                if let tint { shape.fill(tint) }
            }
            .overlay {
                shape.strokeBorder(rendering == .highContrast ? Palette.cream.opacity(0.65) : Palette.hairline.opacity(0.6),
                                   lineWidth: rendering == .highContrast ? 1.5 : 0.75)
                    .allowsHitTesting(false)
            }
    }
}

/// `Metrics.sheetWidth` or `Metrics.sheetWidthWide`, by name at the call site.
enum SheetWidth {
    case regular, wide
    var points: CGFloat { self == .regular ? Metrics.sheetWidth : Metrics.sheetWidthWide }
}

struct GlassSurface<S: InsettableShape>: ViewModifier {
    @GlassRendering private var rendering
    @Environment(\.reduceMotionEffective) private var reduceMotion
    let shape: S
    let tint: Color?
    let interactive: Bool
    /// `nil`: no shadow (capsules, circles, chips inside a card).
    let elevation: Elevation?

    @Environment(\.onGlass) private var onGlass
    @Environment(\.colorScheme) private var scheme

    /// A wash that glows on a dark card greys a white one, so the light appearance takes half of it.
    private var wash: Color? { scheme == .light ? tint?.opacity(0.5) : tint }

    /// Shapes without depth are clear glass, except a tinted one in the light, which needs the body under its half wash.
    private var hasBody: Bool { elevation != nil || (scheme == .light && tint != nil) }

    func body(content: Content) -> some View {
        if rendering.isSolid {
            let isHighContrast = rendering == .highContrast
            content
                .background {
                    shape.fill(onGlass ? Palette.backgroundInk : Palette.backgroundBottom)
                    if let tint { shape.fill(tint) }
                }
                .overlay(shape.strokeBorder(isHighContrast ? Palette.cream.opacity(0.65) : Palette.stroke,
                                            lineWidth: isHighContrast ? 1.5 : 1).allowsHitTesting(false))
        } else if onGlass {
            // On another surface: a raised quiet fill, no second material, gloss or shadow.
            content
                .background {
                    shape.fill(Palette.panel)
                    if let wash { shape.fill(wash) }
                }
                .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 0.75).allowsHitTesting(false))
        } else if GlassSupport.isLiquid, #available(macOS 26.0, *) {
            // Real Liquid Glass underneath (true refraction on 26) with a body that keeps text readable; the gloss
            // adds the thickness the material can't show on an even backdrop, plus the grain that dithers gradients.
            content
                .environment(\.onGlass, true)
                .background(shape.fill(Palette.surface).opacity(hasBody ? 1 : 0))
                .glassEffect(glass, in: shape)
                .glassGloss(shape, tint: tint, intensity: 0.55)
                .elevated(elevation ?? .rest, visible: elevation != nil)
        } else {
            // macOS 14–25: a real frosted material carries the blur, the same body colour carries the text.
            content
                .environment(\.onGlass, true)
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Palette.surface)
                        if let wash { shape.fill(wash.opacity(0.85)) }
                    }
                }
                .glassGloss(shape, tint: tint, intensity: 0.55)
                .elevated(elevation ?? .rest, visible: elevation != nil)
        }
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        var glass = Glass.regular
        if let wash { glass = glass.tint(wash) }
        if interactive && !reduceMotion { glass = glass.interactive() }
        return glass
    }
}

/// Groups nearby glass shapes so they blend and morph together (macOS 26+); a plain stack before.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder let content: () -> Content
    @GlassRendering private var rendering

    var body: some View {
        if !rendering.isSolid, GlassSupport.isLiquid, #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// Premium Liquid Glass helpers (M26 premium pass)

/// A container that enables glass morphing between its children on macOS 26+.
/// Falls back to a simple HStack on older macOS.
struct GlassMorphContainer<Content: View>: View {
    var spacing: CGFloat = 20
    let namespace: Namespace.ID
    @ViewBuilder let content: () -> Content
    @GlassRendering private var rendering

    var body: some View {
        if !rendering.isSolid, GlassSupport.isLiquid, #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// Shared-element glass morph for selection (tab bar, sidebar, dock).
/// On macOS 26+: uses glassEffectUnion with the provided namespace.
/// On older macOS: uses matchedGeometryEffect as fallback.
struct GlassMorphSelection: ViewModifier {
    let isSelected: Bool
    let id: String
    let namespace: Namespace.ID
    let accent: Color
    @GlassRendering private var rendering
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        if isSelected, rendering.isSolid {
            content.modifier(SolidSelection(accent: accent, highContrast: rendering == .highContrast))
        } else if isSelected, GlassSupport.isLiquid, #available(macOS 26.0, *) {
            if reduceMotion {
                content.glassEffect(.regular.tint(accent.opacity(0.22)), in: Capsule(style: .continuous))
            } else {
                content
                    .glassEffect(.regular.tint(accent.opacity(0.22)), in: Capsule(style: .continuous))
                    .glassEffectID(id, in: namespace)
            }
        } else if isSelected {
            content.background {
                Capsule(style: .continuous)
                    .fill(accent.opacity(0.22))
                    .matchedGeometryEffect(id: id, in: namespace, isSource: !reduceMotion)
            }
        } else {
            content
        }
    }
}

private struct SolidSelection: ViewModifier {
    let accent: Color
    let highContrast: Bool

    func body(content: Content) -> some View {
        content
            .background {
                Capsule(style: .continuous).fill(Palette.backgroundBottom)
                Capsule(style: .continuous).fill(accent.opacity(0.22))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(highContrast ? Palette.cream.opacity(0.65) : accent.opacity(0.45),
                                  lineWidth: highContrast ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Applies glass morph selection styling (liquid glass on 26+, matched geometry before).
    func glassMorphSelected(_ isSelected: Bool, id: String, in namespace: Namespace.ID, accent: Color) -> some View {
        modifier(GlassMorphSelection(isSelected: isSelected, id: id, namespace: namespace, accent: accent))
    }
}

/// The window's light. See `AuroraBackdrop`; kept under this name because every screen already asks for it.
struct GlassBackdrop: View {
    /// The section's accent. Not drawn: an accent is as bright as text, and the lights behind text are measured with
    /// the atmosphere's own colours only.
    let accent: Color
    var atmosphere: WorkspaceAtmosphere? = nil

    var body: some View {
        AuroraBackdrop(atmosphere: atmosphere ?? .home)
    }
}

/// One press and hover grammar (M26 D3): a `Palette.hover` wash under the pointer with a slight lift, a slight sink
/// while pressed, on `Motion.hover` and `Motion.press`. With Reduce Motion the wash still appears and a press dims instead of moving.
struct Pressable<S: Shape>: ViewModifier {
    let pressed: Bool
    let shape: S
    let lift: Bool
    /// For a caller that also changes its ink under the pointer (a text link, a dismiss cross).
    let onHover: ((Bool) -> Void)?
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        let hot = hovering && isEnabled
        content
            .overlay(shape.fill(Palette.hover).opacity(hot ? 1 : 0).allowsHitTesting(false))
            .scaleEffect(scale(hot: hot))
            .opacity(pressed && reduceMotion ? 0.8 : 1)
            .contentShape(shape)
            .contentShape(.focusEffect, shape) // the keyboard focus ring follows the control's own outline
            .motionAnimation(Motion.press, value: pressed)
            .motionAnimation(Motion.hover, value: hot)
            .onHover { inside in
                hovering = inside
                onHover?(inside && isEnabled)
            }
    }

    private func scale(hot: Bool) -> CGFloat {
        if reduceMotion { return 1 }
        if pressed { return 0.975 }
        return hot && lift ? 1.012 : 1
    }
}

/// One soft beat on a destructive confirm and on Put Back success in the main window (M26 D3).
enum Haptic {
    @MainActor static func beat() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    @MainActor static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
    @MainActor static func generic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

extension View {
    /// See `Pressable`. `shape` is the wash and the hit area (a capsule by default).
    func pressable<S: Shape>(pressed: Bool = false, in shape: S = Capsule(), lift: Bool = true,
                             onHover: ((Bool) -> Void)? = nil) -> some View {
        modifier(Pressable(pressed: pressed, shape: shape, lift: lift, onHover: onHover))
    }
}

/// On macOS 26 a selected tab is tinted glass applied to the label itself (inside a `GlassEffectContainer` a glass
/// *background* is composited above its siblings and covers the text) and morphs to the next tab through
/// `glassEffectID`; before 26 the caller's matched-geometry fill glides instead.
struct TabGlass: ViewModifier {
    @GlassRendering private var rendering
    @Environment(\.reduceMotionEffective) private var reduceMotion
    let selected: Bool
    let accent: Color
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if selected && rendering.isSolid {
            content.modifier(SolidSelection(accent: accent, highContrast: rendering == .highContrast))
        } else if selected, GlassSupport.isLiquid, #available(macOS 26.0, *) {
            if reduceMotion {
                content.glassEffect(.regular.tint(accent.opacity(0.22)), in: Capsule(style: .continuous))
            } else {
                content
                    .glassEffect(.regular.tint(accent.opacity(0.22)), in: Capsule(style: .continuous))
                    .glassEffectID(id, in: namespace)
            }
        } else {
            content
        }
    }
}

extension View {
    /// See `TabGlass`.
    func tabGlass(selected: Bool, accent: Color, id: String, in namespace: Namespace.ID) -> some View {
        modifier(TabGlass(selected: selected, accent: accent, id: id, namespace: namespace))
    }
}

/// Primary action: the one teal control. `onAccent` is dark ink on the bright teal of the dark appearance and white
/// on the deep teal of the light one; both pass AA at this size. Disabled, it drops the accent and matches a disabled secondary button, so the
/// accent fill only ever marks something you can press.
struct PrimaryButtonStyle: ButtonStyle {
    /// `large` and `hero` are the scan controls: the one action of a footer, and of a whole landing page.
    enum Size { case regular, large, hero }
    var size = Size.regular
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let accent = Palette.freeAction
        configuration.label
            .font(font)
            .padding(.horizontal, size == .hero ? 34 : size == .large ? Metrics.block : Metrics.header)
            .padding(.vertical, size == .regular ? Metrics.control : 0)
            .frame(minHeight: size == .hero ? 58 : size == .large ? 45 : nil)
            .foregroundStyle(isEnabled ? Palette.onAccent : Palette.disabledInk)
            .background {
                Capsule().fill(isEnabled
                               ? LinearGradient(colors: [Palette.pool, accent], startPoint: .top, endPoint: .bottom)
                               : LinearGradient(colors: [Palette.panelStrong, Palette.panelStrong], startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                Capsule().strokeBorder(LinearGradient(colors: isEnabled
                    ? [Palette.gloss.opacity(hovering ? 0.72 : 0.36), Palette.gloss.opacity(0.08)]
                    : [Palette.hairline, Palette.hairline], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .elevated(.rest, visible: isEnabled)
            .pressable(pressed: configuration.isPressed, onHover: { hovering = $0 })
    }

    private var font: Font {
        switch size {
        case .regular: TypeScale.bodyStrong
        case .large: TypeScale.lead.weight(.bold)
        case .hero: TypeScale.title.weight(.bold)
        }
    }
}

/// Secondary action: clear glass capsule. `compact`: a smaller one for a choice inside a settings row (M24).
struct SecondaryButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? TypeScale.body : TypeScale.bodyEmphasis)
            .padding(.horizontal, compact ? Metrics.inner : 15)
            .padding(.vertical, compact ? Metrics.inset : Metrics.compact)
            .foregroundStyle(isEnabled ? Palette.cream : Palette.disabledInk)
            .glassCapsule(interactive: isEnabled)
            .overlay {
                Capsule().strokeBorder(Palette.hairline.opacity(isEnabled ? 1 : 0.4), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .pressable(pressed: configuration.isPressed)
    }
}

/// A quiet caption link ("Scan Again", "Open Trash"): `ink` at rest, cream under the pointer, padded to a 24 pt target.
struct LinkButtonStyle: ButtonStyle {
    var ink: Color = Palette.secondary
    /// False inside a line of text, where the padding would push the lines apart.
    var padded = true
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(!isEnabled ? Palette.disabledInk : hovering ? Palette.cream : ink)
            .padding(.vertical, padded ? Metrics.inset : 0)
            .padding(.horizontal, padded ? Metrics.tight : 0)
            .pressable(pressed: configuration.isPressed, lift: false, onHover: { hovering = $0 })
    }
}

/// A small capsule drawn without system glass, for windows that are never key or sit over any desktop (the menu-bar
/// window, floating panels), where macOS would desaturate glass. `prominent`: a solid `tint` fill, the card's one action.
struct PillButtonStyle: ButtonStyle {
    var tint: Color = Palette.cream
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TypeScale.note.weight(.semibold))
            .foregroundStyle(!isEnabled ? Palette.disabledInk : prominent ? Palette.onAccent : tint)
            .padding(.horizontal, Metrics.inner)
            .padding(.vertical, Metrics.inset)
            .background {
                Capsule().fill(LinearGradient(colors: !isEnabled ? [Palette.disabledFill, Palette.disabledFill]
                                              : prominent ? [tint, tint.opacity(0.92)]
                                              : [tint.opacity(0.10), tint.opacity(0.10)],
                                              startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                Capsule().strokeBorder(prominent && isEnabled
                    ? LinearGradient(colors: [Palette.gloss.opacity(0.5), Palette.gloss.opacity(0)], startPoint: .top, endPoint: .center)
                    : LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.10)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .pressable(pressed: configuration.isPressed, lift: false)
    }
}

/// Content that draws its own surface and hover (rows, tiles, dock items, round icon buttons): press feedback only.
/// Unlike `.plain`, a disabled row keeps its ink, so an explanation in it stays readable.
struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.93
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .motionAnimation(Motion.press, value: configuration.isPressed)
    }
}

/// Confirms before replacing a scan whose results and selections would otherwise be lost.
struct ReplaceScanButton: View {
    let title: String
    let symbol: String
    let needsConfirmation: Bool
    let action: () -> Void
    @State private var confirming = false

    var body: some View {
        Button {
            if needsConfirmation { confirming = true } else { action() }
        } label: {
            Label(title, systemImage: symbol)
        }
        .alert("Discard current scan?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button(title, role: .destructive, action: action)
        } message: {
            Text("The current results and selections will be discarded. No files will be moved.")
        }
    }
}


/// The sheet fill for a sheet that defines its own padding and width.
struct SheetBackground: View {
    @GlassRendering private var rendering

    var body: some View {
        rendering.isSolid ? Palette.backgroundBottom : Palette.sheet
    }
}

/// A permanent or hard-to-reverse action. Uses a quiet critical tint so the confirmation text remains readable.
struct DestructiveButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var isEnabled
    @GlassRendering private var rendering

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? TypeScale.label : TypeScale.bodyStrong)
            .padding(.horizontal, compact ? Metrics.inner : Metrics.header)
            .padding(.vertical, compact ? Metrics.inset : Metrics.control)
            .foregroundStyle(isEnabled ? Palette.cream : Palette.disabledInk)
            .background {
                Capsule().fill(Palette.backgroundBottom)
                Capsule().fill(isEnabled ? Palette.critical.opacity(0.28) : Palette.disabledFill)
            }
            .overlay {
                Capsule().strokeBorder(isEnabled ? Palette.critical.opacity(rendering == .highContrast ? 1 : 0.7) : Palette.hairline,
                                       lineWidth: rendering == .highContrast ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
            .pressable(pressed: configuration.isPressed)
    }
}
