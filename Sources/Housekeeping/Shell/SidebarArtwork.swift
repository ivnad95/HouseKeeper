import SwiftUI

/// One destination's mark on the rail: an engraved line glyph, not a tile. The rail itself is the glass; the glyph is
/// cut into it, lit from above in the destination's accent. The selected mark glows and sits on the sliding bead
/// (`SidebarSelection`), so the column reads as one instrument with a travelling light rather than a row of buttons.
///
/// Drawn once at `size`, the largest it is ever shown; the sidebar scales the result, so following the pointer never
/// lays it out or draws it again. The glyphs are white-hot in both appearances, so they carry their own shadow.
struct SidebarArtwork: View {
    @GlassRendering private var rendering
    let target: SidebarTarget
    let size: CGFloat
    let selected: Bool

    var body: some View {
        let accent = target.accent
        let mark = self.mark
        ZStack {
            if selected || rendering == .highContrast {
                Circle()
                    .fill(RadialGradient(colors: [accent.opacity(selected ? 0.34 : 0.22), .clear], center: .center,
                                         startRadius: 0, endRadius: size * 0.62))
                    .frame(width: size * 1.24, height: size * 1.24)
            }
            Image(systemName: mark.symbol)
                .font(.system(size: size * mark.scale, weight: selected ? .semibold : .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(glyphStyle(accent))
                .shadow(color: .black.opacity(selected ? 0.50 : 0.34), radius: 0.9, y: 1)
                .shadow(color: accent.opacity(selected ? 0.55 : 0), radius: 4)
        }
        .frame(width: size, height: size)
        .drawingGroup()
        .accessibilityHidden(true)
    }

    /// The cut: bright at the crown, falling into the destination's accent at the foot; quiet but present at rest.
    private func glyphStyle(_ accent: Color) -> LinearGradient {
        let top: Color
        let bottom: Color
        if rendering == .highContrast {
            top = Palette.cream
            bottom = Palette.cream
        } else if selected {
            top = Palette.gloss
            bottom = accent
        } else {
            top = Palette.cream.opacity(0.95)
            bottom = accent.opacity(0.92)
        }
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    /// Line glyphs, one per destination. The bespoke sculpted emblems stay on the Utilities page and the Home hero.
    private var mark: (symbol: String, scale: CGFloat) {
        switch target {
        case .search: ("magnifyingglass", 0.50)
        case .home: ("laptopcomputer", 0.50)
        case .module(.smartCare): ("cross.case", 0.50)
        case .module(.cleanup): ("sparkles", 0.52)
        case .module(.myClutter): ("doc.on.doc", 0.46)
        case .module(.performance): ("waveform.path.ecg", 0.52)
        case .module(.protection): ("lock.shield", 0.50)
        case .module(.applications): ("square.grid.2x2", 0.48)
        case .module(.spaceLens): ("circle.hexagongrid", 0.50)
        case .utilities: ("wrench.and.screwdriver", 0.48)
        case .history: ("clock.arrow.circlepath", 0.50)
        case .settings: ("gearshape", 0.50)
        case .disk: ("internaldrive", 0.50)
        case .bin: ("trash", 0.50)
        case .pin: ("pin", 0.50)
        }
    }
}
