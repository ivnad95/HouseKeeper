import HousekeepingCore
import SwiftUI

/// Separates what moved from what is still on disk and what may be recovered later.
struct CleanupReceiptView: View {
    let receipt: CleanupReceipt
    var sharedMeasured = true

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.compact) {
            Grid(alignment: .leading, horizontalSpacing: Metrics.gap, verticalSpacing: Metrics.inset) {
                row("Moved to the \(TrashWording.name)", Format.bytes(receipt.movedBytes))
                row("Freed by this move", Format.bytes(receipt.reclaimedBytes))
                if sharedMeasured {
                    row("May remain shared", receipt.sharedBytes > 0 ? "Up to \(Format.bytes(receipt.sharedBytes))" : Format.bytes(0))
                    row("Estimated after emptying the \(TrashWording.name)", Format.bytes(receipt.estimatedReclaimBytes))
                } else {
                    row("Estimated after emptying the \(TrashWording.name)", "Up to \(Format.bytes(receipt.estimatedReclaimBytes))")
                }
            }
            if sharedMeasured && receipt.sharedBytes > 0 {
                Text("Shared data belongs to APFS clones or other hard links and may stay on disk after the \(TrashWording.name) is emptied.")
                    .font(TypeScale.fine)
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !sharedMeasured && receipt.movedCount > 0 {
                Text("Storage Atlas doesn't measure data shared with clones or other hard links, so emptying the \(TrashWording.name) may free less.")
                    .font(TypeScale.fine)
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if receipt.notMovedCount > 0 {
                Text(ResultWording.receiptDetail(receipt, format: Format.bytes))
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Metrics.inner)
        .frame(maxWidth: 480)
        .background(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous).fill(Palette.panel))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cleanup result details")
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .fontWeight(.medium)
                .monospacedDigit()
                .gridColumnAlignment(.trailing)
        }
        .font(TypeScale.caption)
        .accessibilityElement(children: .combine)
    }
}
