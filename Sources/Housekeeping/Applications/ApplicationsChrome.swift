import HousekeepingCore
import SwiftUI

/// Small visual pieces shared by the Applications screens (tab capsule, header search,
/// empty state). Prefixed `Apps…` so they never collide with other modules' helpers.

extension ApplicationsModel.Tab {
    var symbol: String {
        switch self {
        case .uninstaller: "trash.square"
        case .updates: "arrow.down.app"
        case .leftovers: "puzzlepiece.extension"
        }
    }
}

/// Uninstaller / Updates / Leftovers: one glass capsule; the tinted selection capsule glides to the chosen tab
/// (`matchedGeometryEffect`). On macOS 26 the selection is a tinted glass capsule in its own `GlassEffectContainer`
/// and morphs between tabs instead (`glassEffectID`, M26 D6/D10); the bar around it is then a quiet fill, since glass
/// never sits on glass.
struct AppsSectionTabs: View {
    @Binding var tab: ApplicationsModel.Tab
    @Namespace private var highlight
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        GlassGroup(spacing: Metrics.pair) {
            HStack(spacing: Metrics.pair) {
                ForEach(ApplicationsModel.Tab.allCases) { item in
                    AppsTabButton(item: item, selected: item == tab, highlight: highlight) {
                        Motion.perform(reduceMotion, Motion.snappy) { tab = item }
                    }
                }
            }
        }
        .padding(3)
        .background {
            // A hairline only: a fill lightened the right end over the backdrop glow below 4.5:1 for the labels.
            if GlassSupport.isLiquid { Capsule().strokeBorder(Palette.hairline, lineWidth: 1) }
        }
        .modifier(AppsTabsBar())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Section")
    }
}

/// The glass bar on macOS 14–25; nothing on 26, where the selection itself is the glass.
private struct AppsTabsBar: ViewModifier {
    func body(content: Content) -> some View {
        if GlassSupport.isLiquid { content } else { content.glassCapsule() }
    }
}

private struct AppsTabButton: View {
    let item: ApplicationsModel.Tab
    let selected: Bool
    let highlight: Namespace.ID
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        let accent = ModuleStyle.of(.applications).accent
        Button(action: action) {
            HStack(spacing: Metrics.inset) {
                Image(systemName: item.symbol)
                    .font(TypeScale.label.weight(.semibold))
                    .foregroundStyle(selected ? accent : Palette.tertiary)
                    .symbolEffect(.bounce, value: !reduceMotion && selected)
                Text(item.rawValue)
                    .font(selected ? TypeScale.bodyStrong : TypeScale.bodyEmphasis)
                    .foregroundStyle(selected ? Palette.cream : Palette.secondary)
            }
            .padding(.horizontal, Metrics.gap)
            .padding(.vertical, 7)
            .background {
                let capsule = Capsule(style: .continuous)
                if selected, !GlassSupport.isLiquid {
                    selection(capsule, accent: accent)
                } else if hovering, !selected {
                    capsule.fill(Palette.hover)
                }
            }
            .tabGlass(selected: selected, accent: accent, id: "apps.tab", in: highlight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            Motion.perform(reduceMotion, Motion.quick) { hovering = inside }
        }
        .accessibilityLabel(item.rawValue)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }

    /// The selected tab's capsule on macOS 14–25: a tinted fill that glides between tabs.
    private func selection(_ capsule: Capsule, accent: Color) -> some View {
        let fill = LinearGradient(colors: [accent.opacity(0.28), accent.opacity(0.11)], startPoint: .top, endPoint: .bottom)
        return capsule.fill(fill)
                .overlay(capsule.strokeBorder(LinearGradient(colors: [accent.opacity(0.50), accent.opacity(0.08)],
                                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                .matchedGeometryEffect(id: "apps.tab", in: highlight)
    }
}

/// A floating glass search field for a page header.
struct AppsHeaderSearch: View {
    let prompt: String
    @Binding var text: String
    var width: CGFloat = 160

    var body: some View {
        HStack(spacing: Metrics.inset) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.tertiary).accessibilityHidden(true)
            // The placeholder is drawn here in an explicit colour: the field's own placeholder came out dark and
            // unreadable on this glass while the field had focus (it's the window's first text field).
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .frame(width: width)
                .overlay(alignment: .leading) {
                    if text.isEmpty {
                        Text(prompt).foregroundStyle(Palette.tertiary).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(prompt)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").contentShape(Rectangle().inset(by: -5)) // ~24 pt target (M22 HT-3)
                }
                    .buttonStyle(RowIconButtonStyle())
                    .foregroundStyle(Palette.tertiary)
                    .accessibilityLabel("Clear search")
            }
        }
        .font(TypeScale.body)
        .padding(.horizontal, Metrics.inner)
        .padding(.vertical, Metrics.compact)
        .glassCapsule()
    }
}

/// An empty list or report: a squircle tile, a title, the plain count ("0 apps") and one line of help.
struct AppsEmptyState: View {
    let symbol: String
    let tint: Color
    let title: String
    var count: String?
    var message = ""

    var body: some View {
        StatePanel(symbol: symbol, tint: tint, title: title, message: message, count: count, layout: .panel)
    }
}

/// A column's quiet small-caps heading, inset to line up with the rows below it.
struct AppsColumnCaption: View {
    let text: String
    var first = false

    var body: some View {
        SectionCaption(text)
            .padding(.leading, Metrics.control)
            .padding(.top, first ? Metrics.inset : Metrics.gap)
            .padding(.bottom, Metrics.inset)
    }
}
