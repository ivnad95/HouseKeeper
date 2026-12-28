import HousekeepingCore
import SwiftUI

/// Explains the four classifications below the review columns.
struct CleaningTierLegend: View {
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metrics.compact) {
                ForEach(CleaningTier.allCases) { tier in
                    HStack(spacing: Metrics.tight) {
                        ClassificationChip(tier: tier, compact: true)
                        Text(tier.explanation)
                            .font(TypeScale.fine)
                            .foregroundStyle(Palette.tertiary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
