import HousekeepingCore
import SwiftUI

extension View {
    /// The M5 sheets' chrome: `sheetChrome(.wide)` (M26 D1). Callers that still pass a width get the wide one.
    func m5SheetChrome(width: CGFloat = Metrics.sheetWidthWide) -> some View {
        sheetChrome(.wide)
    }

    /// A quiet inset block inside a sheet (lists, commands): a fill, never glass on glass.
    func m5SheetInset() -> some View {
        padding(Metrics.inner)
            .frame(maxWidth: .infinity, alignment: .leading)
            .insetSurface()
    }
}

/// Confirmation for commands that change the system: what happens, the exact commands, and
/// whether macOS will ask for an administrator password.
struct SystemStepConfirmSheet: View {
    let title: String
    let message: String
    var warnings: [String] = []
    /// Set when the action removes something: its classification, shown and read out before the buttons.
    var tier: CleaningTier?
    let steps: [SystemStep]
    let confirmTitle: String
    /// M8: steps Housekeeper's helper runs (no password prompt).
    var throughHelper: (SystemStep) -> Bool = { _ in false }
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.header) {
            HStack(spacing: Metrics.gap) {
                IconTile(symbol: "terminal", accent: Palette.amber, size: 48, prominent: true)
                VStack(alignment: .leading, spacing: Metrics.pair) {
                    Text(title).font(TypeScale.title).accessibilityAddTraits(.isHeader)
                    Text(message)
                        .font(TypeScale.body)
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let tier {
                HStack(spacing: Metrics.compact) {
                    ClassificationChip(tier: tier)
                    Text(tier.explanation)
                        .font(TypeScale.body)
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true) // the chip's hint says the same
                }
            }
            ForEach(warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(TypeScale.body).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
            }
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: Metrics.inset) {
                    SectionCaption("Commands").padding(.leading, Metrics.tight)
                    ScrollView {
                        VStack(alignment: .leading, spacing: Metrics.tight) {
                            ForEach(Array(steps.flatMap(\.commands).enumerated()), id: \.offset) { _, command in
                                Text(command.shellLine).font(TypeScale.mono).textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                    .m5SheetInset()
                }
            }
            let asksPassword = steps.contains { $0.needsAdmin && !throughHelper($0) }
            let usesHelper = steps.contains(where: throughHelper)
            if asksPassword || usesHelper {
                VStack(alignment: .leading, spacing: Metrics.inset) {
                    if asksPassword {
                        Label("macOS will ask for an administrator password.", systemImage: "person.badge.key")
                    }
                    if usesHelper {
                        Label("HouseKeeper's helper runs \(steps.allSatisfy(throughHelper) ? "this" : "part of this") as administrator, without a password prompt.",
                              systemImage: "checkmark.shield")
                    }
                }
                .font(TypeScale.body)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Metrics.control) {
                Spacer()
                Button("Cancel", action: onCancel).buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button(confirmTitle, action: onConfirm).buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .sheetChrome(.wide)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Confirm: \(title)")
    }
}
