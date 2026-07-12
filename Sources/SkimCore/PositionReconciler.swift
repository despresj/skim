import Foundation

/// Re-derives a saved reading position when the segmentation that produced its
/// token index no longer matches the app's. The durable half of a position is
/// the word-start character offset (`anchors` from `Ledger.tokenize`); given the
/// current anchors, the nearest word at or before the saved offset is where the
/// reader resumes. See docs/tokenizer-v2-proposal.md §5.
public enum PositionReconciler {
    /// Index of the word whose start anchor is nearest at or below `offset`,
    /// clamped to the valid range. Empty anchors resume at 0.
    public static func tokenIndex(nearestTo offset: Int, anchors: [Int]) -> Int {
        guard !anchors.isEmpty else { return 0 }
        // Binary search: the last anchor <= offset, or 0 when all are above.
        var low = 0
        var high = anchors.count - 1
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            if anchors[mid] <= offset {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }
}
