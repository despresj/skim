import SwiftUI

/// Editable, stable wrapper around the pure sectioner's output. The generated id
/// survives reordering and becomes the durable section id at finalization.
struct PDFSectionPlan: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var title: String
    var ordinal: Int
    var origin: DocumentSectionOrigin
    var blockIds: [String]
    var pageStart: Int
    var pageEnd: Int
    var wordCount: Int
    var isIncluded: Bool
    var readItemId: String?
    var createdAt: Date?

    init(
        id: String = UUID().uuidString,
        draft: DocumentSectionDraft,
        isIncluded: Bool = true
    ) {
        self.id = id
        title = draft.title
        ordinal = draft.ordinal
        origin = draft.origin
        blockIds = draft.blockIds
        pageStart = draft.pageStart
        pageEnd = draft.pageEnd
        wordCount = draft.wordCount
        self.isIncluded = isIncluded
        readItemId = nil
        createdAt = nil
    }

    init(section: DocumentSection, isIncluded: Bool = true) {
        id = section.id
        title = section.title
        ordinal = section.ordinal
        origin = section.origin
        blockIds = section.blockIds
        pageStart = section.pageStart
        pageEnd = section.pageEnd
        wordCount = section.wordCount
        self.isIncluded = isIncluded
        readItemId = section.readItemId
        createdAt = section.createdAt
    }

    func materialize(documentId: String, at date: Date) -> DocumentSection {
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
            createdAt: createdAt ?? date,
            updatedAt: date)
    }
}

/// The brief handoff between proving the text and entering the reading
/// instrument. It makes a very long PDF feel finite without turning Skim into a
/// document manager.
struct PDFSectionReviewView: View {
    let documentTitle: String
    let pageCount: Int
    let blocks: [DocumentBlock]
    let defaultWPM: Int
    let isRevision: Bool
    @Binding var sections: [PDFSectionPlan]
    let onBack: () -> Void
    let onFinish: () -> Void
    let onCancel: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showingRevisionConfirmation = false

    private var included: [PDFSectionPlan] {
        sections.filter(\.isIncluded)
    }

    private var includedWords: Int {
        included.reduce(0) { $0 + $1.wordCount }
    }

    var body: some View {
        ZStack {
            ReadingCanvas()

            VStack(spacing: 0) {
                header
                Rectangle().fill(Color.readingBorder).frame(height: 1)

                ScrollView {
                    VStack(spacing: 0) {
                        intro
                        summary
                            .padding(.top, 22)

                        LazyVStack(spacing: 10) {
                            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                                sectionRow(section, at: index)
                            }
                        }
                        .padding(.top, 22)

                        Text("Sections continue automatically when you finish one. You can rename them again from Reads.")
                            .font(.footnote)
                            .foregroundStyle(Color.readingMuted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .padding(.top, 20)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 28)
                    .padding(.bottom, 36)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityIdentifier("pdf-sections")
        .confirmationDialog(
            "Update this PDF’s reads?",
            isPresented: $showingRevisionConfirmation,
            titleVisibility: .visible
        ) {
            Button("Update Reads") { onFinish() }
            Button("Keep reviewing", role: .cancel) {}
        } message: {
            Text("Skim will replace the approved section set with this path, preserve progress where its source text still exists, and remove reads you left out.")
        }
    }

    @ViewBuilder
    private var header: some View {
        if dynamicTypeSize.isAccessibilitySize || horizontalSizeClass == .compact {
            VStack(spacing: 4) {
                HStack(spacing: 10) {
                    backButton
                    Spacer()
                    cancelButton
                }
                finishButton
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Color.readingBackground.opacity(0.96))
        } else {
            HStack(spacing: 10) {
                backButton
                Spacer()
                cancelButton
                finishButton
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 62)
            .background(Color.readingBackground.opacity(0.96))
        }
    }

    private var backButton: some View {
        Button(action: onBack) {
            Label("Proof", systemImage: "chevron.left")
                .font(.callout.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.readingMuted)
        .accessibilityIdentifier("pdf-sections.back")
    }

    private var cancelButton: some View {
        Button(isRevision ? "Close" : "Cancel", action: onCancel)
            .font(.callout.weight(.medium))
            .foregroundStyle(Color.readingMuted)
            .frame(minHeight: 44)
            .buttonStyle(.plain)
    }

    private var finishButton: some View {
        Button(isRevision ? "Update Reads" : "Add to Reads") {
            if isRevision {
                showingRevisionConfirmation = true
            } else {
                onFinish()
            }
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(Color.readingOnAccent)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Color.readingAccent, in: Capsule())
        .buttonStyle(.plain)
        .disabled(included.isEmpty || includedWords == 0)
        .opacity(included.isEmpty || includedWords == 0 ? 0.42 : 1)
        .accessibilityIdentifier("pdf-sections.finish")
    }

    private var intro: some View {
        VStack(spacing: 9) {
            Text("THE READING PATH")
                .font(.caption2.weight(.semibold))
                .tracking(2.4)
                .foregroundStyle(Color.readingAccent)
                .accessibilityHidden(true)
            Text(documentTitle)
                .font(.headline.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(Color.readingForeground)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .accessibilityLabel("Document: \(documentTitle)")
            Text(isRevision ? "Review the updated reading path." : "A long source should still feel finishable.")
                .font(.title2.bold())
                .fontDesign(.serif)
                .foregroundStyle(Color.readingForeground)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(isRevision
                 ? "Your approved reads stay unchanged until you confirm this updated path."
                 : "Skim followed the author’s structure where it could, then made calm stopping points where it couldn’t.")
                .font(.callout)
                .foregroundStyle(Color.readingMuted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(maxWidth: 520)
        }
    }

    private var summary: some View {
        HStack(spacing: 0) {
            metric(value: "\(included.count)", label: included.count == 1 ? "SECTION" : "SECTIONS")
            divider
            metric(value: "\(pageCount)", label: pageCount == 1 ? "PAGE" : "PAGES")
            divider
            metric(value: compactDuration(words: includedWords), label: "AT YOUR PACE")
        }
        .padding(.vertical, 18)
        .background(Color.readingSurface.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(Color.readingBorder, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(included.count) sections, \(pageCount) pages, \(compactDuration(words: includedWords)) at your pace")
    }

    private func metric(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(Color.readingForeground)
            Text(label)
                .font(.caption2.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(Color.readingMuted)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle().fill(Color.readingBorder).frame(width: 1, height: 36)
    }

    private func sectionRow(_ section: PDFSectionPlan, at index: Int) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                Text("\(index + 1)")
                    .font(.caption.weight(.bold))
                    .fontDesign(.monospaced)
                    .foregroundStyle(section.isIncluded ? Color.readingAccent : Color.readingMuted)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Color.readingBackground.opacity(0.74), in: Circle())

                VStack(alignment: .leading, spacing: 7) {
                    TextField("Section title", text: titleBinding(for: section.id))
                        .font(.headline.weight(.semibold))
                        .fontDesign(.serif)
                        .foregroundStyle(Color.readingForeground)
                        .textFieldStyle(.plain)
                        .disabled(!section.isIncluded)
                        .accessibilityIdentifier("pdf-sections.title.\(section.id)")

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            Text("pp. \(section.pageStart + 1)–\(section.pageEnd + 1)")
                            Text("·")
                            Text(compactDuration(words: section.wordCount))
                            Text("·")
                            Text(section.origin.displayLabel)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Pages \(section.pageStart + 1)–\(section.pageEnd + 1)")
                            Text(compactDuration(words: section.wordCount))
                            Text(section.origin.displayLabel)
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.readingMuted)
                    .accessibilityElement(children: .combine)

                    if section.wordCount > 12_000 {
                        Label("This is a long section; split it for an easier stopping point.", systemImage: "arrow.triangle.branch")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.readingAccent)
                    }
                }

                Spacer(minLength: 4)
                sectionMenu(section, at: index)
            }
        }
        .padding(15)
        .background(Color.readingSurface.opacity(section.isIncluded ? 0.7 : 0.35),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(Color.readingBorder, lineWidth: 1))
        .opacity(section.isIncluded ? 1 : 0.58)
        .accessibilityIdentifier("pdf-sections.row.\(section.id)")
    }

    private func sectionMenu(_ section: PDFSectionPlan, at index: Int) -> some View {
        Menu {
            Button(section.isIncluded ? "Leave out of reading" : "Include in reading",
                   systemImage: section.isIncluded ? "eye.slash" : "eye") {
                mutate(section.id) { $0.isIncluded.toggle() }
            }
            Button("Move earlier", systemImage: "arrow.up") { move(index, by: -1) }
                .disabled(index == 0)
            Button("Move later", systemImage: "arrow.down") { move(index, by: 1) }
                .disabled(index >= sections.count - 1)
            Divider()
            Button("Split near the middle", systemImage: "rectangle.split.2x1") {
                split(section, at: index)
            }
            .disabled(section.blockIds.count < 2)
            Button("Merge with next", systemImage: "rectangle.portrait.on.rectangle.portrait") {
                mergeWithNext(at: index)
            }
            .disabled(index >= sections.count - 1)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.readingMuted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for section \(index + 1), \(section.title)")
    }

    private func titleBinding(for id: String) -> Binding<String> {
        Binding(
            get: { sections.first(where: { $0.id == id })?.title ?? "" },
            set: { value in mutate(id) { $0.title = value } })
    }

    private func mutate(_ id: String, _ edit: (inout PDFSectionPlan) -> Void) {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
        edit(&sections[index])
    }

    private func move(_ index: Int, by delta: Int) {
        let destination = index + delta
        guard sections.indices.contains(index), sections.indices.contains(destination) else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            sections.swapAt(index, destination)
            normalizeOrdinals()
        }
    }

    private func mergeWithNext(at index: Int) {
        guard sections.indices.contains(index), sections.indices.contains(index + 1) else { return }
        let next = sections[index + 1]
        sections[index].blockIds += next.blockIds
        sections[index].pageStart = min(sections[index].pageStart, next.pageStart)
        sections[index].pageEnd = max(sections[index].pageEnd, next.pageEnd)
        sections[index].wordCount += next.wordCount
        sections[index].origin = .manual
        sections[index].isIncluded = sections[index].isIncluded || next.isIncluded
        sections.remove(at: index + 1)
        normalizeOrdinals()
    }

    private func split(_ section: PDFSectionPlan, at index: Int) {
        let byID = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
        let sourceBlocks = section.blockIds.compactMap { byID[$0] }
        guard sourceBlocks.count >= 2 else { return }

        let target = max(1, section.wordCount / 2)
        var running = 0
        var cut = 1
        for blockIndex in 0..<(sourceBlocks.count - 1) {
            running += sourceBlocks[blockIndex].wordCount
            cut = blockIndex + 1
            if running >= target { break }
        }

        let first = Array(sourceBlocks[..<cut])
        let second = Array(sourceBlocks[cut...])
        guard !first.isEmpty, !second.isEmpty else { return }

        sections[index] = plan(
            id: section.id,
            title: section.title + " — Part 1",
            blocks: first,
            ordinal: index,
            isIncluded: section.isIncluded,
            readItemId: section.readItemId,
            createdAt: section.createdAt)
        sections.insert(plan(
            title: section.title + " — Part 2",
            blocks: second,
            ordinal: index + 1,
            isIncluded: section.isIncluded), at: index + 1)
        normalizeOrdinals()
    }

    private func plan(
        id: String = UUID().uuidString,
        title: String,
        blocks: [DocumentBlock],
        ordinal: Int,
        isIncluded: Bool = true,
        readItemId: String? = nil,
        createdAt: Date? = nil
    ) -> PDFSectionPlan {
        let draft = DocumentSectionDraft(
            title: title,
            ordinal: ordinal,
            origin: .manual,
            blockIds: blocks.map(\.id),
            pageStart: blocks.map(\.pageStart).min() ?? 0,
            pageEnd: blocks.map(\.pageEnd).max() ?? 0,
            wordCount: blocks.reduce(0) { $0 + $1.wordCount })
        var section = PDFSectionPlan(id: id, draft: draft, isIncluded: isIncluded)
        section.readItemId = readItemId
        section.createdAt = createdAt
        return section
    }

    private func normalizeOrdinals() {
        for index in sections.indices { sections[index].ordinal = index }
    }

    private func compactDuration(words: Int) -> String {
        let seconds = Double(words) / Double(max(1, defaultWPM)) * 60
        if seconds < 60 { return "<1 min" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "~\(minutes) min" }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "~\(hours) hr" : "~\(hours)h \(remainder)m"
    }
}

private extension DocumentSectionOrigin {
    var displayLabel: String {
        switch self {
        case .outline: "PDF outline"
        case .heading: "Heading"
        case .tableOfContents: "Contents"
        case .automatic: "Natural break"
        case .manual: "Edited"
        }
    }
}
