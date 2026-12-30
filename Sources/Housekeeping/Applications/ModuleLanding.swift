import HousekeepingCore
import SwiftUI

/// The landing every module without a page of its own uses: a heading, one glass card with the module's ring, its
/// short features and controls, and optionally more content under the card. It scrolls when the window is short, and
/// drops the ring when it is narrow.
struct ModuleLanding<Controls: View, Below: View>: View {
    let style: ModuleStyle
    var title: String?
    var claim: String?
    var symbol: String?
    let pills: [(symbol: String, text: String)]
    var maxWidth: CGFloat = 900
    /// A shorter ring, for a page with more content under the card.
    var compact = false
    /// Room for a control that sits above the page (App Manager's tabs).
    var topInset: CGFloat = 0
    @ViewBuilder let controls: () -> Controls
    @ViewBuilder let below: () -> Below

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                LandingHeading(title: title ?? style.title, claim: claim ?? style.claim)
                    .staggeredAppear(0)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: Metrics.block) {
                        OpticalRing(tint: style.accent, side: compact ? 116 : 204) { tile(compact ? 52 : 92) }
                            .accessibilityHidden(true)
                        actions.frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
                    }
                    actions.frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(compact ? Metrics.section : Metrics.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: Metrics.cardRadius, tint: style.accent.opacity(0.08))
                .staggeredAppear(1)
                below()
            }
            .padding(.horizontal, Metrics.page)
            .padding(.top, topInset + Metrics.inner)
            .padding(.bottom, Metrics.inner)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func tile(_ size: CGFloat) -> some View {
        IconTile(symbol: symbol ?? style.symbol, accent: style.accent, size: size, prominent: true)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: compact ? Metrics.inner : Metrics.section) {
            LandingPills(pills: pills, accent: style.accent)
            controls()
        }
    }
}

extension ModuleLanding where Below == EmptyView {
    init(style: ModuleStyle, title: String? = nil, claim: String? = nil, symbol: String? = nil,
         pills: [(symbol: String, text: String)], topInset: CGFloat = 0,
         @ViewBuilder controls: @escaping () -> Controls) {
        self.init(style: style, title: title, claim: claim, symbol: symbol, pills: pills, topInset: topInset,
                  controls: controls, below: { EmptyView() })
    }
}

/// A landing's title and one-line claim.
struct LandingHeading: View {
    let title: String
    let claim: String

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.inset) {
            Text(title)
                .font(TypeScale.page)
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Text(claim)
                .font(TypeScale.lead)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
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

/// The landing's one action, the same in every module.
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
