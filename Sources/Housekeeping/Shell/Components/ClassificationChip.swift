import HousekeepingCore
import SwiftUI

/// Compact tier badge for list rows and summaries.
struct ClassificationChip: View {
    let tier: CleaningTier
    var compact = false

    var body: some View {
        Label(compact ? shortTitle : tier.title, systemImage: tier.symbol)
            .font(compact ? TypeScale.micro : TypeScale.captionStrong)
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? Metrics.tight : Metrics.inset)
            .padding(.vertical, compact ? 2 : Metrics.tight)
            .background(Capsule().fill(background))
            .fixedSize()
            .accessibilityLabel(tier.title)
            .accessibilityHint(tier.explanation)
    }

    private var shortTitle: String {
        switch tier {
        case .recommended: "Rec."
        case .reviewRequired: "Review"
        case .advanced: "Adv."
        case .protected: "Locked"
        }
    }

    private var foreground: Color {
        switch tier {
        case .recommended: Palette.mint
        case .reviewRequired: Palette.warning
        case .advanced: Palette.pool
        case .protected: Palette.tertiary
        }
    }

    private var background: Color {
        foreground.opacity(0.14)
    }
}

/// Tier summary counts for confirm sheets and review headers.
struct TierBreakdown: View {
    let counts: [CleaningTier: Int]

    var body: some View {
        let ordered = CleaningTier.allCases.filter { (counts[$0] ?? 0) > 0 }
        if ordered.isEmpty { EmptyView() } else {
            FlowLayout(spacing: Metrics.compact) {
                ForEach(ordered) { tier in
                    HStack(spacing: Metrics.tight) {
                        ClassificationChip(tier: tier)
                        Text(Format.items(counts[tier] ?? 0))
                            .font(TypeScale.caption)
                            .foregroundStyle(Palette.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Selection by confidence")
        }
    }
}

/// Simple horizontal flow for chips (no third-party layout dependency).
private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        let width = maxWidth.isFinite ? maxWidth : subviews.reduce(CGFloat(0)) {
            $0 + $1.sizeThatFits(.unspecified).width
        } + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}