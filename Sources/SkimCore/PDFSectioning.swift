import Foundation

/// A structural hint discovered before proofing. Page indices are zero based.
public struct PDFSectionHint: Equatable, Sendable {
    public var title: String
    public var pageIndex: Int
    public var level: Int

    public init(title: String, pageIndex: Int, level: Int = 1) {
        self.title = title
        self.pageIndex = pageIndex
        self.level = level
    }
}

public struct PDFSectioningConfiguration: Equatable, Sendable {
    public var targetWords: Int
    public var authoredSectionSplitWords: Int
    /// Unstructured documents at or below ~20 minutes at Skim's 400 WPM default
    /// stay whole instead of being split merely to hit the fallback target.
    public var singleSectionWords: Int

    public init(
        targetWords: Int = 6_000,
        authoredSectionSplitWords: Int = 12_000,
        singleSectionWords: Int = 8_000
    ) {
        self.targetWords = max(1, targetWords)
        self.authoredSectionSplitWords = max(targetWords, authoredSectionSplitWords)
        self.singleSectionWords = max(targetWords, singleSectionWords)
    }
}

/// Stable, persistence-free output of section detection. The caller can present
/// these drafts for editing before materializing them as `DocumentSection`s.
public struct DocumentSectionDraft: Equatable, Sendable {
    public var title: String
    public var ordinal: Int
    public var origin: DocumentSectionOrigin
    public var blockIds: [String]
    public var pageStart: Int
    public var pageEnd: Int
    public var wordCount: Int

    public init(
        title: String,
        ordinal: Int,
        origin: DocumentSectionOrigin,
        blockIds: [String],
        pageStart: Int,
        pageEnd: Int,
        wordCount: Int
    ) {
        self.title = title
        self.ordinal = ordinal
        self.origin = origin
        self.blockIds = blockIds
        self.pageStart = pageStart
        self.pageEnd = pageEnd
        self.wordCount = wordCount
    }

    public func materialize(
        documentId: String,
        id: String,
        readItemId: String? = nil,
        at date: Date
    ) -> DocumentSection {
        DocumentSection(
            id: id,
            documentId: documentId,
            readItemId: readItemId,
            title: title,
            ordinal: ordinal,
            origin: origin,
            blockIds: blockIds,
            pageStart: pageStart,
            pageEnd: pageEnd,
            wordCount: wordCount,
            createdAt: date,
            updatedAt: date
        )
    }
}

public enum PDFSectioner {
    /// Authored structure wins in this strict order: outline, corrected heading
    /// hierarchy, table-of-contents matches, then word-count fallback.
    public static func makeSections(
        documentTitle: String,
        blocks: [DocumentBlock],
        outline: [PDFSectionHint] = [],
        tableOfContents: [PDFSectionHint] = [],
        configuration: PDFSectioningConfiguration = .init()
    ) -> [DocumentSectionDraft] {
        let readable = blocks
            .filter { !$0.isExcluded && !$0.readingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { lhs, rhs in
                lhs.ordinal == rhs.ordinal ? lhs.id < rhs.id : lhs.ordinal < rhs.ordinal
            }
        guard !readable.isEmpty else { return [] }

        let candidates: [Candidate]
        if let mapped = mappedHints(outline, to: readable, origin: .outline), !mapped.isEmpty {
            candidates = prefixedIfNeeded(mapped, title: documentTitle, origin: .outline)
        } else if !headingCandidates(in: readable).isEmpty {
            candidates = prefixedIfNeeded(
                headingCandidates(in: readable), title: documentTitle, origin: .heading
            )
        } else if let mapped = mappedHints(
            tableOfContents, to: readable, origin: .tableOfContents
        ), !mapped.isEmpty {
            candidates = prefixedIfNeeded(mapped, title: documentTitle, origin: .tableOfContents)
        } else {
            return fallbackSections(
                title: documentTitle,
                blocks: readable,
                targetWords: configuration.targetWords,
                singleSectionWords: configuration.singleSectionWords
            )
        }

        var authored: [DraftSlice] = []
        for index in candidates.indices {
            let start = candidates[index].blockIndex
            let end = index + 1 < candidates.count ? candidates[index + 1].blockIndex : readable.count
            guard start < end else { continue }
            authored.append(DraftSlice(
                title: candidates[index].title,
                origin: candidates[index].origin,
                blocks: Array(readable[start..<end])
            ))
        }

        var result: [DocumentSectionDraft] = []
        for slice in authored {
            let words = slice.blocks.reduce(0) { $0 + $1.wordCount }
            if words > configuration.authoredSectionSplitWords {
                let pieces = chunk(slice.blocks, targetWords: configuration.targetWords)
                for (part, piece) in pieces.enumerated() {
                    result.append(draft(
                        title: "\(slice.title) — Part \(part + 1)",
                        ordinal: result.count,
                        origin: slice.origin,
                        blocks: piece
                    ))
                }
            } else {
                result.append(draft(
                    title: slice.title,
                    ordinal: result.count,
                    origin: slice.origin,
                    blocks: slice.blocks
                ))
            }
        }
        return result
    }

    private struct Candidate {
        var title: String
        var blockIndex: Int
        var origin: DocumentSectionOrigin
    }

    private struct DraftSlice {
        var title: String
        var origin: DocumentSectionOrigin
        var blocks: [DocumentBlock]
    }

    private static func mappedHints(
        _ hints: [PDFSectionHint],
        to blocks: [DocumentBlock],
        origin: DocumentSectionOrigin
    ) -> [Candidate]? {
        guard !hints.isEmpty else { return nil }
        let validHints = hints
            .filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.pageIndex >= 0 }
            .sorted {
                if $0.pageIndex != $1.pageIndex { return $0.pageIndex < $1.pageIndex }
                if $0.level != $1.level { return $0.level < $1.level }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        guard !validHints.isEmpty else { return nil }
        let rootLevel = validHints.map(\.level).min() ?? 1
        var roots = validHints.filter { $0.level == rootLevel }
        // PDF outlines commonly wrap every chapter in a single level-zero
        // book-title node. Treating only that node as a boundary collapses the
        // whole book into one section, so descend to the first useful sibling
        // level when the root is merely a container.
        if roots.count == 1 {
            let deeperLevels = Set(validHints.map(\.level))
                .filter { $0 > rootLevel }
                .sorted()
            if let usefulLevel = deeperLevels.first(where: { level in
                validHints.lazy.filter { $0.level == level }.prefix(2).count == 2
            }) {
                roots = validHints.filter { $0.level == usefulLevel }
            }
        }
        var result: [Candidate] = []
        var usedIndices = Set<Int>()
        for hint in roots {
            let index = blocks.firstIndex { $0.pageEnd >= hint.pageIndex } ?? blocks.count - 1
            guard usedIndices.insert(index).inserted else { continue }
            result.append(Candidate(
                title: cleanTitle(hint.title),
                blockIndex: index,
                origin: origin
            ))
        }
        return result.sorted { $0.blockIndex < $1.blockIndex }
    }

    private static func headingCandidates(in blocks: [DocumentBlock]) -> [Candidate] {
        let headings = blocks.enumerated().filter { $0.element.kind == .heading }
        guard !headings.isEmpty else { return [] }
        let rootLevel = headings.compactMap { $0.element.headingLevel }.min()
        return headings.compactMap { index, block in
            if let rootLevel, (block.headingLevel ?? rootLevel) != rootLevel { return nil }
            return Candidate(
                title: cleanTitle(block.readingText),
                blockIndex: index,
                origin: .heading
            )
        }
    }

    private static func prefixedIfNeeded(
        _ candidates: [Candidate],
        title: String,
        origin: DocumentSectionOrigin
    ) -> [Candidate] {
        guard let first = candidates.first else { return [] }
        guard first.blockIndex != 0 else { return candidates }
        return [Candidate(title: cleanTitle(title), blockIndex: 0, origin: origin)] + candidates
    }

    private static func fallbackSections(
        title: String,
        blocks: [DocumentBlock],
        targetWords: Int,
        singleSectionWords: Int
    ) -> [DocumentSectionDraft] {
        let totalWords = blocks.reduce(0) { $0 + $1.wordCount }
        if totalWords <= singleSectionWords {
            return [draft(title: cleanTitle(title), ordinal: 0, origin: .automatic, blocks: blocks)]
        }
        let pieces = chunk(blocks, targetWords: targetWords)
        if pieces.count == 1 {
            return [draft(title: cleanTitle(title), ordinal: 0, origin: .automatic, blocks: pieces[0])]
        }
        return pieces.enumerated().map { part, piece in
            draft(
                title: "\(cleanTitle(title)) — Part \(part + 1)",
                ordinal: part,
                origin: .automatic,
                blocks: piece
            )
        }
    }

    /// Blocks are the paragraph-safe boundary. A single oversized block remains
    /// intact so sectioning can never drop or duplicate source text.
    private static func chunk(_ blocks: [DocumentBlock], targetWords: Int) -> [[DocumentBlock]] {
        guard !blocks.isEmpty else { return [] }
        var result: [[DocumentBlock]] = []
        var current: [DocumentBlock] = []
        var words = 0
        for block in blocks {
            let blockWords = block.wordCount
            if !current.isEmpty && words + blockWords > targetWords {
                result.append(current)
                current = []
                words = 0
            }
            current.append(block)
            words += blockWords
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func draft(
        title: String,
        ordinal: Int,
        origin: DocumentSectionOrigin,
        blocks: [DocumentBlock]
    ) -> DocumentSectionDraft {
        DocumentSectionDraft(
            title: cleanTitle(title),
            ordinal: ordinal,
            origin: origin,
            blockIds: blocks.map(\.id),
            pageStart: blocks.map(\.pageStart).min() ?? 0,
            pageEnd: blocks.map(\.pageEnd).max() ?? 0,
            wordCount: blocks.reduce(0) { $0 + $1.wordCount }
        )
    }

    private static func cleanTitle(_ title: String) -> String {
        let clean = title.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return clean.isEmpty ? "Untitled" : clean
    }
}

public struct PDFSectionAssembly: Equatable, Sendable {
    public var text: String
    public var blocks: [DocumentBlock]

    public init(text: String, blocks: [DocumentBlock]) {
        self.text = text
        self.blocks = blocks
    }
}

/// Produces the exact final section body and stamps every contributing block with
/// its UTF-16 range in that body. Source Lens uses these ranges as its durable
/// join from the reader cursor back to PDF geometry.
public enum PDFSectionAssembler {
    public static func assemble(section: DocumentSection, blocks: [DocumentBlock]) -> PDFSectionAssembly {
        let byId = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
        var assembled = ""
        var updated: [DocumentBlock] = []
        for id in section.blockIds {
            guard var block = byId[id], !block.isExcluded else { continue }
            let value = block.readingText
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if !assembled.isEmpty { assembled += "\n\n" }
            let location = assembled.utf16.count
            assembled += value
            block.sectionId = section.id
            block.canonicalRange = UTF16TextRange(location: location, length: value.utf16.count)
            updated.append(block)
        }
        return PDFSectionAssembly(text: assembled, blocks: updated)
    }
}
