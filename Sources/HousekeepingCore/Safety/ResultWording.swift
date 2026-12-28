import Foundation

/// What the screens after a move or an Undo say, so every module reports what happened and the next step the same
/// way. Nothing here decides anything: the counts come from `TrashOutcome` and `UndoOutcome`.
public enum ResultWording {
    public static func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }

    public static func movedDetail(count: Int) -> String {
        "\(items(count)). Moving to the \(TrashWording.name) hasn't freed any space yet. Empty the \(TrashWording.name) in Finder to recover space, or use Undo to put items back."
    }

    public static func estimateDetail(estimated: Int64, format: (Int64) -> String) -> String {
        "Moving these items frees no space yet. Estimated space after emptying the \(TrashWording.name): \(format(estimated))."
    }

    public static func receiptDetail(_ receipt: CleanupReceipt, format: (Int64) -> String) -> String {
        guard receipt.notMovedCount > 0 else { return "" }
        return "\(items(receipt.notMovedCount)) (\(format(receipt.notMovedBytes))) of the \(items(receipt.selectedCount)) you selected remained in place; see below for why."
    }

    /// "Put back 3 items", or "Nothing was put back" (never "Put back 0 items").
    public static func putBackTitle(restored: Int) -> String {
        restored == 0 ? "Nothing was put back" : "Put back \(items(restored))"
    }

    /// The line under the Undo title. `allBack` is what a full success says on that screen.
    public static func putBackDetail(restored: Int, failed: Int,
                                     allBack: String = "Everything is back where it was.") -> String {
        let bin = TrashWording.name
        let next = "Anything still in the \(bin) stays there: see why below, or open the \(bin) and drag items back yourself."
        switch (restored > 0, failed > 0) {
        case (true, false): return allBack
        case (true, true): return "Some items couldn't be put back. " + next
        case (false, true): return "Nothing could be put back. " + next
        case (false, false):
            return "Nothing from this move is in the \(bin) any more (it may have been emptied), so there was nothing to put back."
        }
    }

    /// The line under "Nothing was moved".
    public static func nothingMovedDetail(failed: Int) -> String {
        failed > 0
            ? "None of the selected items could be moved, so nothing changed. The list below says why each one stayed."
            : "None of the selected items could be moved, so nothing changed. They may have moved since the scan: scan again to refresh the list."
    }
}
