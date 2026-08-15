import Foundation

/// A word and its measured position inside generated speech audio. The app gets
/// these from OpenAI's word-timestamp transcription response, then hands them to
/// `SpeechTiming` to reconcile the transcript with Skim's canonical word stream.
public struct TranscribedWordTiming: Codable, Equatable, Sendable {
    public let word: String
    public let start: Double
    public let end: Double

    public init(word: String, start: Double, end: Double) {
        self.word = word
        self.start = start
        self.end = end
    }
}

/// The instant at which the paused prose tracker should move to one canonical
/// Skim token while speech audio is playing.
public struct SpeechCue: Equatable, Sendable {
    public let tokenIndex: Int
    public let start: Double
    public let end: Double

    public init(tokenIndex: Int, start: Double, end: Double) {
        self.tokenIndex = tokenIndex
        self.start = start
        self.end = end
    }
}

/// Reconciles a generated-audio transcript with Skim's canonical tokens. Exact
/// normalized matches anchor real word timestamps; any unmatched source tokens
/// (numbers, hyphenation, or transcription normalization) are interpolated
/// between the surrounding anchors. With no usable transcript it falls back to
/// duration-weighted cues, so the tracker still completes with the audio rather
/// than drifting on an unrelated WPM clock.
public enum SpeechTiming {
    /// `AVAudioPlayer` resets `currentTime` to zero immediately after some MP3s
    /// finish. Preserve the final time observed while it was still playing so a
    /// normal end is not mistaken for a decode/playback failure on the next poll.
    public static func playbackReachedEnd(
        currentTime: Double,
        lastObservedTime: Double,
        duration: Double,
        tolerance: Double = 0.25
    ) -> Bool {
        guard duration.isFinite, duration > 0 else { return false }
        let threshold = max(0, duration - max(0, tolerance))
        return currentTime >= threshold || lastObservedTime >= threshold
    }

    /// The first playable cue at or after a persisted token position. Cached
    /// narration may begin earlier than that position because chunks are stable
    /// document partitions; this is the seek point that prevents replaying it.
    public static func cueIndex(
        atOrAfter tokenIndex: Int,
        in cues: [SpeechCue]
    ) -> Int? {
        cues.firstIndex { $0.tokenIndex >= tokenIndex }
    }

    /// Cue active at one media-clock time. Unlike a forward-only cursor this
    /// deliberately supports backward seeks, so a 10-second replay moves both
    /// the audio and Skim's canonical word highlight to the same earlier point.
    public static func cueIndex(
        at playbackTime: Double,
        in cues: [SpeechCue]
    ) -> Int? {
        guard !cues.isEmpty, playbackTime.isFinite else { return nil }
        if playbackTime <= cues[0].start { return 0 }

        var lower = 0
        var upper = cues.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if cues[middle].start <= playbackTime {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return max(0, lower - 1)
    }

    public static func cues(
        tokens: ArraySlice<ReadingToken>,
        transcript: [TranscribedWordTiming],
        duration: Double
    ) -> [SpeechCue] {
        guard !tokens.isEmpty else { return [] }
        let safeDuration = max(0, duration)
        let source = Array(tokens)
        let measured = transcript.filter {
            $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.end >= $0.start
        }

        var anchors: [Int: TranscribedWordTiming] = [:]
        var transcriptCursor = 0
        for (localIndex, token) in source.enumerated() {
            let wanted = normalize(token.text)
            guard !wanted.isEmpty, transcriptCursor < measured.count else { continue }

            let searchEnd = min(measured.count, transcriptCursor + 5)
            var match: Int?
            for j in transcriptCursor..<searchEnd {
                let candidate = normalize(measured[j].word)
                if candidate == wanted || looselyMatches(candidate, wanted) {
                    match = j
                    break
                }
                // A spoken/transcribed hyphenated source word can arrive as two
                // timestamp words ("well-known" -> "well", "known").
                if j + 1 < measured.count,
                   candidate + normalize(measured[j + 1].word) == wanted {
                    let joined = TranscribedWordTiming(
                        word: measured[j].word + measured[j + 1].word,
                        start: measured[j].start,
                        end: measured[j + 1].end)
                    anchors[localIndex] = joined
                    transcriptCursor = j + 2
                    match = nil
                    break
                }
            }
            if let match {
                anchors[localIndex] = measured[match]
                transcriptCursor = match + 1
            }
        }

        let weights = source.map(weight)
        var starts = Array(repeating: 0.0, count: source.count)
        var ends = Array(repeating: 0.0, count: source.count)

        let anchorIndices = anchors.keys.sorted()
        if anchorIndices.isEmpty {
            fill(0..<source.count, from: 0, to: safeDuration,
                 weights: weights, starts: &starts, ends: &ends)
        } else {
            for i in anchorIndices {
                guard let timing = anchors[i] else { continue }
                starts[i] = min(safeDuration, timing.start)
                ends[i] = min(safeDuration, max(timing.start, timing.end))
            }

            if let first = anchorIndices.first, first > 0 {
                fill(0..<first, from: 0, to: starts[first],
                     weights: weights, starts: &starts, ends: &ends)
            }

            for pair in zip(anchorIndices, anchorIndices.dropFirst()) {
                let lo = pair.0 + 1
                let hi = pair.1
                guard lo < hi else { continue }
                fill(lo..<hi, from: ends[pair.0], to: starts[pair.1],
                     weights: weights, starts: &starts, ends: &ends)
            }

            if let last = anchorIndices.last, last + 1 < source.count {
                fill((last + 1)..<source.count, from: ends[last], to: safeDuration,
                     weights: weights, starts: &starts, ends: &ends)
            }
        }

        // Clamp malformed or overlapping timestamp output into one monotonic cue
        // stream. The audio clock can then binary-search it in either direction.
        var floor = 0.0
        return source.indices.map { i in
            let start = min(safeDuration, max(floor, starts[i]))
            let end = min(safeDuration, max(start, ends[i]))
            floor = start
            return SpeechCue(tokenIndex: source[i].tokenIndex, start: start, end: end)
        }
    }

    private static func fill(
        _ range: Range<Int>,
        from rawStart: Double,
        to rawEnd: Double,
        weights: [Double],
        starts: inout [Double],
        ends: inout [Double]
    ) {
        guard !range.isEmpty else { return }
        let start = max(0, rawStart)
        let end = max(start, rawEnd)
        let total = range.reduce(0.0) { $0 + weights[$1] }
        guard total > 0 else { return }
        var cursor = start
        for i in range {
            starts[i] = cursor
            cursor += (end - start) * weights[i] / total
            ends[i] = cursor
        }
    }

    private static func weight(_ token: ReadingToken) -> Double {
        let length = Double(max(1, normalize(token.text).count))
        let spokenLength = pow(length, 0.35)
        let pause = min(2.4, max(0.75, token.delayMultiplier))
        return spokenLength * pause
    }

    private static func looselyMatches(_ a: String, _ b: String) -> Bool {
        guard min(a.count, b.count) >= 4 else { return false }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }

    private static func normalize(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }
}
