import HousekeepingCore
import SwiftUI

/// Explains the four classifications below the review columns.
struct CleaningTierLegend: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Metrics.inner) {
                ForEach(CleaningTier.allCases) { tier in
                    entry(tier)
                }
            }
            Grid(alignment: .topLeading, horizontalSpacing: Metrics.inner, verticalSpacing: Metrics.compact) {
                GridRow {
                    entry(.recommended)
                    entry(.reviewRequired)
                }
                GridRow {
                    entry(.advanced)
                    entry(.protected)
                }
            }
        }
        .padding(.vertical, Metrics.compact)
    }

    private func entry(_ tier: CleaningTier) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Metrics.tight) {
                ClassificationChip(tier: tier, compact: true)
                if tier != .reviewRequired {
                    Text(tier.title)
                        .font(TypeScale.fine)
                        .fontWeight(.medium)
                        .foregroundStyle(Palette.secondary)
                }
            }
            Text(summary(tier))
                .font(TypeScale.fine)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 150, idealWidth: 150, maxWidth: .infinity, alignment: .leading)
        .help(tier.explanation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tier.title). \(tier.explanation)")
    }

    private func summary(_ tier: CleaningTier) -> String {
        switch tier {
        case .recommended: "Low risk; usually preselected."
        case .reviewRequired: "Check the path and reason first."
        case .advanced: "Check consequences; never preselected."
        case .protected: "Housekeeper won't move these items."
        }
    }
}
