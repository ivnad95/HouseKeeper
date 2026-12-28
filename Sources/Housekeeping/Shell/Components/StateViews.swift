import SwiftUI

/// Shared layout for empty, loading and error states. It uses quiet content, so it can sit on the window
/// backdrop or inside a glass panel.
struct StatePanel: View {
    enum Layout {
        /// Fills a page or column.
        case page
        /// Fills a panel inside a page.
        case panel
        /// Takes only the height it needs inside a section card.
        case inline
    }

    let symbol: String
    var tint: Color = Palette.tertiary
    let title: String
    var message = ""
    var count: String?
    var layout: Layout = .panel
    var working = false
    var actionTitle: String?
    var prominent = false
    var actionHint: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            if layout != .inline { Spacer(minLength: 0) }
            if working {
                WorkingSpinner(size: layout == .page ? 32 : 24, tint: tint)
                    .frame(height: layout == .page ? 64 : 40)
                    .accessibilityHidden(true)
            } else {
                IconTile(symbol: symbol, accent: tint, size: layout == .panel ? 52 : 64, prominent: layout != .panel)
            }
            Group {
                if working { Text(title).workingText() } else { Text(title) }
            }
            .font(layout == .panel ? TypeScale.headline : TypeScale.title)
            .foregroundStyle(Palette.textPrimary)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, layout == .panel ? Metrics.inner : Metrics.header)

            if count != nil || !message.isEmpty {
                VStack(spacing: Metrics.compact) {
                    if let count { Badge(text: count) }
                    if !message.isEmpty {
                        Text(message)
                            .font(TypeScale.body)
                            .foregroundStyle(Palette.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: Metrics.stateMessageWidth)
                    }
                }
                .accessibilityElement(children: .combine)
                .padding(.top, Metrics.compact)
            }

            if let actionTitle, let action {
                Group {
                    if prominent {
                        Button(actionTitle, action: action).buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button(actionTitle, action: action).buttonStyle(SecondaryButtonStyle())
                    }
                }
                .accessibilityHint(actionHint ?? "")
                .padding(.top, Metrics.section)
            }
            if layout != .inline { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: layout == .inline ? nil : .infinity)
        .padding(padding)
    }

    private var padding: CGFloat {
        switch layout {
        case .page: Metrics.stateInset
        case .panel: Metrics.page
        case .inline: Metrics.card
        }
    }
}

struct EmptyStateView: View {
    let symbol: String
    let tint: Color
    let title: String
    let message: String
    /// A working state ("Still measuring"): the title carries the light sweep (M25).
    var working = false

    var body: some View {
        if working {
            StatePanel(symbol: symbol, tint: tint, title: title, message: message, layout: .page, working: true)
        } else {
            StatePanel(symbol: symbol, tint: tint, title: title, message: message, layout: .page)
        }
    }
}

/// Loading content with an optional real progress fraction. Without a fraction it shows no percentage.
struct LoadingStateView: View {
    var title = "Loading…"
    var message = ""
    var rows = 3
    /// The actual fraction completed, when the underlying work reports one.
    var progress: Double?
    var cancel: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.inner) {
            HStack(spacing: Metrics.control) {
                WorkingSpinner(size: 16).accessibilityHidden(true)
                Text(title).font(TypeScale.headline).foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Metrics.compact)
                if let cancel {
                    Button("Cancel", action: cancel).buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
            if !message.isEmpty {
                Text(message).font(TypeScale.body).foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let progress {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(Palette.freeAction)
                    .accessibilityLabel(title)
            }
            if rows > 0 {
                VStack(spacing: Metrics.pair) {
                    ForEach(0..<rows, id: \.self) { index in
                        SkeletonRow(seed: index)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .padding(Metrics.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// An error with an optional recovery action. Inline errors fit inside a card or sheet.
struct ErrorStateView: View {
    let title: String
    let message: String
    var inline = false
    var retryTitle = "Try Again"
    var retry: (() -> Void)?

    var body: some View {
        if inline {
            HStack(alignment: .top, spacing: Metrics.control) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Palette.critical)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    Text(title).font(TypeScale.bodyStrong).foregroundStyle(Palette.textPrimary)
                    Text(message).font(TypeScale.body).foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Metrics.compact)
                if let retry {
                    Button(retryTitle, action: retry).buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
            .padding(Metrics.inner)
            .insetSurface(tint: Palette.critical.opacity(0.10))
            .accessibilityElement(children: .contain)
        } else {
            StatePanel(symbol: "exclamationmark.triangle", tint: Palette.critical, title: title, message: message,
                       actionTitle: retry == nil ? nil : retryTitle, action: retry)
        }
    }
}
