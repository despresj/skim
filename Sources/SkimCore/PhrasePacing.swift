import Foundation

/// Display pacing for phrase reading. A phrase's *natural* time is the exact sum
/// of its members' paced durations — but shown raw, that rhythm strobes: a lone
/// content word flashes by at one word-beat between phrases holding three. This
/// redistributes time **within each sentence**: short units are raised to a
/// minimum hold, funded proportionally by the sentence's longer phrases, and the
/// sentence's total time stays exactly equal to word mode — so progress, time
/// estimates, exports, and the WPM label remain truthful.
///
/// Chunk reading time is sublinear in word count (one fixation covers a short
/// idea unit), so shaving a phrase toward its floor costs less than it gives.
/// Two comfort guarantees bound every donor: it keeps at least
/// `donorRetention` of its natural time, and never holds shorter than its own
/// final (boundary-carrying) word would have held alone — boundary pauses are
/// never traded away.
public enum PhrasePacing {
    /// Minimum display hold for any unit, as a multiple of the base word beat
    /// (60/wpm). 1.4 matches the clause-pause weight: nothing on screen ever
    /// feels quicker than a comma.
    public static let minimumHoldFactor = 1.4
    /// A donor phrase keeps at least this fraction of its natural time.
    public static let donorRetention = 0.7

    /// Per-phrase display durations for a whole stream, grouped by sentence.
    /// Index-aligned with `phrases`. Zero WPM yields zeros, like `Pacing`.
    public static func durations(
        phrases: [PhraseToken],
        tokens: [ReadingToken],
        wpm: Double
    ) -> [Double] {
        guard wpm > 0, !phrases.isEmpty else {
            return Array(repeating: 0, count: phrases.count)
        }
        var out: [Double] = []
        out.reserveCapacity(phrases.count)
        var i = 0
        while i < phrases.count {
            var j = i + 1
            while j < phrases.count, phrases[j].sentenceIndex == phrases[i].sentenceIndex { j += 1 }
            out.append(contentsOf: sentenceDurations(phrases[i..<j], tokens: tokens, wpm: wpm))
            i = j
        }
        return out
    }

    /// Durations for one sentence's phrases (a contiguous slice sharing a
    /// `sentenceIndex`). The reader calls this per sentence at the live band.
    public static func sentenceDurations(
        _ group: ArraySlice<PhraseToken>,
        tokens: [ReadingToken],
        wpm: Double
    ) -> [Double] {
        guard wpm > 0 else { return Array(repeating: 0, count: group.count) }

        func memberSeconds(_ i: Int) -> Double {
            Pacing.secondsPerToken(wpm: wpm, multiplier: tokens[i].delayMultiplier,
                                   boundary: tokens[i].boundary)
        }

        var natural: [Double] = []
        var lastMember: [Double] = []
        natural.reserveCapacity(group.count)
        lastMember.reserveCapacity(group.count)
        for phrase in group {
            natural.append(phrase.wordRange.reduce(0.0) { $0 + memberSeconds($1) })
            lastMember.append(memberSeconds(phrase.wordRange.upperBound - 1))
        }

        var result = natural
        guard natural.count > 1 else { return result }

        // Receivers: units under the minimum hold. Donors: everything that can
        // fund them while keeping its own comfort guarantees.
        let minHold = minimumHoldFactor * (60.0 / wpm)
        var deficit = 0.0
        var capacity = [Double](repeating: 0, count: natural.count)
        for k in natural.indices {
            if natural[k] < minHold {
                deficit += minHold - natural[k]
            } else {
                let keep = max(minHold, donorRetention * natural[k], lastMember[k])
                capacity[k] = max(0, natural[k] - keep)
            }
        }
        let totalCapacity = capacity.reduce(0, +)
        guard deficit > 0, totalCapacity > 0 else { return result }

        // Transfer conserves the sentence total exactly: what the receivers gain
        // is drawn from donors in proportion to their spare capacity. When the
        // sentence can't fully fund the floors, everyone rises pro rata.
        let draw = min(deficit, totalCapacity)
        let receiverScale = draw / deficit
        for k in natural.indices {
            if natural[k] < minHold {
                result[k] = natural[k] + (minHold - natural[k]) * receiverScale
            } else if capacity[k] > 0 {
                result[k] = natural[k] - draw * (capacity[k] / totalCapacity)
            }
        }
        return result
    }
}
