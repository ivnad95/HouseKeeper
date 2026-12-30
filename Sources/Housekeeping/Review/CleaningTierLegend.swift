import HousekeepingCore
import SwiftUI

/// Explains the four classifications below the review columns.
struct CleaningTierLegend: View {
    /// In a short window the rows need the height more; every chip still explains itself on hover.
    var hiddenWhenShort = false
    @Environment(\.pageHeight) private var pageHeight

    var body: some View {
        if !hiddenWhenShort || pageHeight >= 700 { legend.padding(.vertical, Metrics.compact) }
    }

    private var legend: some View {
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
    }

    private func entry(_ tier: CleaningTier) -> some View {
        VStack(alignment: .leading, spacing: Metrics.tight) {
            HStack(spacing: Metrics.tight) {
                ClassificationChip(tier: tier, compact: true)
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

extension EnvironmentValues {
    /// The height a page has, for parts that only belong in a tall window.
    @Entry var pageHeight: CGFloat = .infinity
}

/// Tells the views inside how tall their page is.
struct PageHeightReader: ViewModifier {
    @State private var height: CGFloat = .infinity

    func body(content: Content) -> some View {
        content
            .environment(\.pageHeight, height)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}
