import SwiftUI

/// The sculpted glass medallion for one destination. Drawn once at `size`, the largest it is ever shown; the sidebar
/// scales the result, so following the pointer never lays it out or draws it again.
///
/// The glyph and the light are white in both appearances, so the body under them has a dark foot in both.
struct SidebarArtwork: View {
    @GlassRendering private var rendering
    let target: SidebarTarget
    let size: CGFloat
    let selected: Bool

    var body: some View {
        let accent = target.accent
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        ZStack {
            shape.fill(Palette.sculptureShade)
            shape.fill(LinearGradient(colors: [accent.opacity(selected ? 0.58 : 0.34), Palette.sculptureShade.opacity(0.70)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            // The light comes from the top left, as on every other glass surface.
            shape.fill(LinearGradient(colors: [Palette.gloss.opacity(selected ? 0.34 : 0.18), .clear],
                                      startPoint: .topLeading, endPoint: .center))
            if let emblem {
                OpticalUtilityEmblem(kind: emblem, accent: accent, size: size * 0.86)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(Palette.gloss)
            }
            rim(shape, accent: accent)
        }
        .frame(width: size, height: size)
        .drawingGroup()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func rim(_ shape: RoundedRectangle, accent: Color) -> some View {
        // Line widths are for the largest size, so they are heavier than they look at rest.
        if rendering == .highContrast {
            shape.strokeBorder(Palette.cream.opacity(selected ? 0.95 : 0.65), lineWidth: 2.4)
        } else {
            shape.strokeBorder(LinearGradient(colors: [Palette.gloss.opacity(selected ? 0.90 : 0.42),
                                                       accent.opacity(selected ? 0.75 : 0.34),
                                                       Palette.gloss.opacity(selected ? 0.36 : 0.14)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing),
                               lineWidth: selected ? 2 : 1.4)
        }
    }

    private var emblem: OpticalUtilityEmblem.Kind? {
        switch target {
        case .module(.cleanup): .cleanup
        case .module(.myClutter): .clutter
        case .module(.performance): .performance
        case .module(.protection): .protection
        case .module(.applications): .applications
        case .module(.spaceLens): .atlas
        case .history: .recovery
        default: nil
        }
    }

    private var symbol: String {
        switch target {
        case .search: "magnifyingglass"
        case .home: "laptopcomputer"
        case .module(.smartCare): "waveform.path.ecg"
        case .utilities: "wrench.and.screwdriver.fill"
        default: "gearshape.fill"
        }
    }
}
