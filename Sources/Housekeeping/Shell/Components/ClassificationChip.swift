import HousekeepingCore
import SwiftUI

/// Compact tier badge for list rows and summaries.
struct ClassificationChip: View {
    let tier: CleaningTier
    var compact = false

    var body: some View {
        HStack(spacing: Metrics.tight) {
            Image(systemName: tier.symbol)
                .foregroundStyle(tier.colour)
                .accessibilityHidden(true)
            Text(compact && tier == .reviewRequired ? "Review" : tier.title)
                .foregroundStyle(Palette.textPrimary)
        }
        .font(compact ? TypeScale.micro : TypeScale.captionStrong)
        .chipSurface(tint: tier.colour, compact: compact)
        .fixedSize()
        .help(tier.explanation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tier.title)
        .accessibilityHint(tier.explanation)
    }
}

extension CleaningTier {
    var colour: Color {
        switch self {
        case .recommended: Palette.classificationRecommended
        case .reviewRequired: Palette.classificationReview
        case .advanced: Palette.classificationAdvanced
        case .protected: Palette.classificationProtected
        }
    }
}

/// Tier summary counts for confirm sheets and review headers.
struct TierBreakdown: View {
    let counts: [CleaningTier: Int]

    var body: some View {
        let ordered = CleaningTier.allCases.filter { (counts[$0] ?? 0) > 0 }
        if ordered.isEmpty { EmptyView() } else {
            ChipFlowLayout(spacing: Metrics.compact) {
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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Selection by classification")
            .accessibilityValue(ordered.map { "\($0.title), \(Format.items(counts[$0] ?? 0))" }.joined(separator: "; "))
        }
    }
}

/// Simple horizontal flow for chips (no third-party layout dependency).
struct ChipFlowLayout: Layout {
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
        let width = maxWidth.isFinite ? maxWidth : max(0, x - spacing)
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
