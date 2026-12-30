import HousekeepingCore
import SwiftUI

/// The redesigned landing for a module whose first step isn't a plain `ModuleFlow` scan: the same heading, glass card
/// and optical ring as `LandingView`, with short pills and room for the module's own controls (a folder menu, live
/// counts, a different action). App Manager, its Updates tab, File Explorer and Storage Atlas use it.
struct ModuleLanding<Controls: View>: View {
    let style: ModuleStyle
    var title: String?
    var claim: String?
    var symbol: String?
    let pills: [(symbol: String, text: String)]
    var maxWidth: CGFloat = 900
    /// A shorter ring, for a page with more content under the card.
    var compact = false
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            VStack(alignment: .leading, spacing: Metrics.inset) {
                Text(title ?? style.title)
                    .font(TypeScale.page)
                    .tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                Text(claim ?? style.claim)
                    .font(TypeScale.lead)
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .staggeredAppear(0)
            HStack(alignment: .center, spacing: Metrics.block) {
                OpticalRing(tint: style.accent, side: compact ? 116 : 204) {
                    IconTile(symbol: symbol ?? style.symbol, accent: style.accent, size: compact ? 52 : 92, prominent: true)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: compact ? Metrics.inner : Metrics.section) {
                    LandingPills(pills: pills, accent: style.accent)
                    controls()
                }
                .frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
            }
            .padding(compact ? Metrics.section : Metrics.card)
            .glassSurface(cornerRadius: Metrics.cardRadius, tint: style.accent.opacity(0.08))
            .staggeredAppear(1)
        }
        .padding(.horizontal, Metrics.page)
        .padding(.vertical, Metrics.inner)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// A landing's short features as the shared chips, wrapping when one row doesn't fit.
struct LandingPills: View {
    let pills: [(symbol: String, text: String)]
    let accent: Color

    var body: some View {
        ChipFlowLayout(spacing: Metrics.compact) {
            ForEach(pills, id: \.text) { pill in
                Chip(text: pill.text, symbol: pill.symbol, tint: accent)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The promise under every landing action.
struct LandingPromise: View {
    var text = "Nothing moves until you confirm."

    var body: some View {
        Label(text, systemImage: "checkmark.shield")
            .font(TypeScale.caption)
            .foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The landing's one action, worded and placed as in `LandingView`.
struct LandingScanButton: View {
    var title = "Start Scan"
    var symbol = "scope"
    var hint = "Scanning only reads. Nothing changes until you confirm."
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.beat()
            action()
        } label: {
            Label(title, systemImage: symbol)
        }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
            .accessibilityHint(hint)
    }
}
