import Observation
import SwiftUI

enum PDFProofFilter: String, CaseIterable {
    case all = "All"
    case review = "Needs review"
    case flagged = "Flagged"
}

enum PDFProofParsedMode: String, CaseIterable {
    case rendered = "Reading"
    case markdown = "Markdown"
}

enum PDFProofCompactPane: String, CaseIterable {
    case source = "Source"
    case parsed = "Reading text"
}

/// Proof workspace state belongs to the import sheet rather than one stage's
/// view identity. A Sections → Proof round trip and an iPad rotation therefore
/// return to the same page, block, filter, pane, link state, and divider.
@MainActor
@Observable
final class PDFProofWorkspaceState {
    var pageIndex = 0
    var selectedBlockID: String?
    var parsedAnchorBlockID: String?
    var filter: PDFProofFilter = .all
    var parsedMode: PDFProofParsedMode = .rendered
    var compactPane: PDFProofCompactPane = .parsed
    var syncLocked = true
    var sourceFraction: CGFloat = 0.45

    func reset() {
        pageIndex = 0
        selectedBlockID = nil
        parsedAnchorBlockID = nil
        filter = .all
        parsedMode = .rendered
        compactPane = .parsed
        syncLocked = true
        sourceFraction = 0.45
    }
}

/// The trust-building heart of PDF import. Proof keeps source and reading text
/// in the same place, synchronizes by semantic block rather than raw scroll
/// percentage, and states uncertainty honestly when only block-level alignment
/// is available.
struct PDFProofView: View {
    typealias Filter = PDFProofFilter
    typealias ParsedMode = PDFProofParsedMode
    typealias CompactPane = PDFProofCompactPane

    let title: String
    let sourceURL: URL
    let sourcePassword: String?
    let pageCount: Int
    let blocks: [DocumentBlock]
    let flags: [DocumentFlag]
    let contentRevision: Int
    let structureRevision: Int
    let isRevision: Bool
    let isWorking: Bool
    @Bindable var workspace: PDFProofWorkspaceState
    let onUpdateBlock: (DocumentBlock) -> Void
    let onMoveBlock: (DocumentBlock, Int) -> Void
    let onMergeWithNext: (DocumentBlock) -> Void
    let onSplitBlock: (DocumentBlock) -> Void
    let onFlag: (DocumentBlock, DocumentFlagKind) -> Void
    let onResolveFlags: (DocumentBlock) -> Void
    let onReOCR: (DocumentBlock) -> Void
    let onApprove: () -> Void
    let onCancel: () -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var parsedScrollRequest: String?
    @State private var parsedScrollSuppressionID: String?
    @State private var parsedScrollGeneration = 0
    @State private var parsedScrollReleaseTask: Task<Void, Never>?
    @State private var programmaticSourcePage: Int?
    @State private var sourceRevealBlockID: String?
    @State private var parsedUserIsScrolling = false
    @State private var parsedUserScrollEndTask: Task<Void, Never>?
    @State private var parsedViewportBlockID: String?
    @State private var contentCache = PDFProofContentCache()
    @AccessibilityFocusState private var workingStatusFocused: Bool

    private var pageIndex: Int {
        get { workspace.pageIndex }
        nonmutating set { workspace.pageIndex = newValue }
    }

    private var selectedBlockID: String? {
        get { workspace.selectedBlockID }
        nonmutating set { workspace.selectedBlockID = newValue }
    }

    private var parsedAnchorBlockID: String? {
        get { workspace.parsedAnchorBlockID }
        nonmutating set { workspace.parsedAnchorBlockID = newValue }
    }

    private var filter: Filter {
        get { workspace.filter }
        nonmutating set { workspace.filter = newValue }
    }

    private var parsedMode: ParsedMode {
        get { workspace.parsedMode }
        nonmutating set { workspace.parsedMode = newValue }
    }

    private var compactPane: CompactPane {
        get { workspace.compactPane }
        nonmutating set { workspace.compactPane = newValue }
    }

    private var syncLocked: Bool {
        get { workspace.syncLocked }
        nonmutating set { workspace.syncLocked = newValue }
    }

    private var sourceFraction: CGFloat {
        get { workspace.sourceFraction }
        nonmutating set { workspace.sourceFraction = newValue }
    }

    private var pageIndexBinding: Binding<Int> {
        Binding(get: { pageIndex }, set: { pageIndex = $0 })
    }

    private var parsedModeBinding: Binding<ParsedMode> {
        Binding(get: { parsedMode }, set: { parsedMode = $0 })
    }

    private var compactPaneBinding: Binding<CompactPane> {
        Binding(get: { compactPane }, set: { compactPane = $0 })
    }

    private var sourceFractionBinding: Binding<CGFloat> {
        Binding(get: { sourceFraction }, set: { sourceFraction = $0 })
    }

    private var orderedBlocks: [DocumentBlock] {
        contentCache.blocks
    }

    private var visibleBlocks: [DocumentBlock] {
        contentCache.visibleReferences.compactMap { contentCache.block(at: $0.index) }
    }

    private var selectedBlock: DocumentBlock? {
        guard let selectedBlockID else { return nil }
        return contentCache.block(id: selectedBlockID)
    }

    private var unresolvedCount: Int {
        contentCache.unresolvedCount
    }

    private var highlights: [PDFSourceHighlight] {
        guard let selectedBlock else { return [] }
        let regions = selectedBlock.sourceRegions.filter { $0.pageIndex == pageIndex }
        return regions.flatMap { region in
            region.rects.enumerated().map { offset, rect in
                PDFSourceHighlight(
                    id: stableHighlightID(blockID: selectedBlock.id, offset: offset),
                    pageIndex: region.pageIndex,
                    bounds: PDFNormalizedRect(
                        x: rect.x, y: rect.y, width: rect.width, height: rect.height),
                    style: selectedBlock.reviewStatus == .needsReview ? .issue : .primary)
            }
        }
    }

    var body: some View {
        let _ = contentCache.update(
            blocks: blocks,
            flags: flags,
            filter: filter,
            contentRevision: contentRevision,
            structureRevision: structureRevision)
        GeometryReader { geometry in
            let usesCompactHeader = useCompactHeader(width: geometry.size.width)

            ZStack {
                ReadingCanvas()

                VStack(spacing: 0) {
                    header(compact: usesCompactHeader)
                    Rectangle().fill(Color.readingBorder).frame(height: 1)

                    if useSplitLayout(width: geometry.size.width) {
                        PDFProofSplitView(sourceFraction: sourceFractionBinding) {
                            sourcePane
                        } parsed: {
                            parsedPane
                        }
                    } else {
                        compactPicker
                        // Keep both panes alive in compact and Accessibility layouts.
                        // Recreating PDFKit for every pane switch loses zoom and
                        // within-page placement, and can visibly stall on a long PDF.
                        ZStack {
                            sourcePane
                                .opacity(compactPane == .source ? 1 : 0)
                                .allowsHitTesting(compactPane == .source)
                                .accessibilityHidden(compactPane != .source)

                            parsedPane
                                .opacity(compactPane == .parsed ? 1 : 0)
                                .allowsHitTesting(compactPane == .parsed)
                                .accessibilityHidden(compactPane != .parsed)
                        }
                    }
                }
                .disabled(isWorking)
                .accessibilityHidden(isWorking)

                if isWorking {
                    Color.black.opacity(0.16).ignoresSafeArea()
                    ProgressView("Re-reading source…")
                        .font(.callout.weight(.semibold))
                        .tint(Color.readingAccent)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(.ultraThinMaterial, in: Capsule())
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isModal)
                        .accessibilityFocused($workingStatusFocused)
                        .accessibilityIdentifier("pdf-proof.working")
                }
            }
        }
        .onAppear {
            keepSelectionInsideCurrentFilter()
            if selectedBlockID == nil, let first = visibleBlocks.first {
                select(first, driveSource: true)
            }
            restoreParsedAnchor()
        }
        .onChange(of: pageIndex) { oldValue, newValue in
            guard syncLocked, oldValue != newValue else { return }
            if programmaticSourcePage == newValue {
                programmaticSourcePage = nil
                return
            }
            sourcePageChanged(newValue)
        }
        .onChange(of: filter) { _, _ in
            keepSelectionInsideCurrentFilter()
        }
        .onChange(of: structureRevision) { _, _ in
            keepSelectionInsideCurrentFilter()
        }
        .onChange(of: isWorking) { _, working in
            guard working else {
                workingStatusFocused = false
                return
            }
            Task { @MainActor in
                await Task.yield()
                workingStatusFocused = true
            }
        }
        .onDisappear {
            parsedScrollReleaseTask?.cancel()
            parsedScrollReleaseTask = nil
            parsedUserScrollEndTask?.cancel()
            parsedUserScrollEndTask = nil
        }
        .accessibilityIdentifier("pdf-proof")
    }

    private func useSplitLayout(width: CGFloat) -> Bool {
        horizontalSizeClass == .regular && width >= 760 && !dynamicTypeSize.isAccessibilitySize
    }

    private func useCompactHeader(width: CGFloat) -> Bool {
        width < 620 || dynamicTypeSize.isAccessibilitySize
    }

    @ViewBuilder
    private func header(compact: Bool) -> some View {
        if compact {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    cancelButton
                    proofTitle(lineLimit: dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    Spacer(minLength: 2)
                    syncButton
                }

                HStack(spacing: 10) {
                    reviewStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                    approveButton
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 104)
            .background(Color.readingBackground.opacity(0.96))
        } else {
            regularHeader
        }
    }

    private var regularHeader: some View {
        HStack(spacing: 12) {
            cancelButton
            proofTitle(lineLimit: 1)

            Spacer(minLength: 6)
            syncButton
            reviewStatus
            approveButton
        }
        .padding(.horizontal, 12)
        .frame(height: 66)
        .background(Color.readingBackground.opacity(0.96))
    }

    private var cancelButton: some View {
        Button(action: onCancel) {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.readingMuted)
        .accessibilityLabel(
            isRevision ? "Close Proof without updating reads" : "Cancel PDF import")
    }

    private func proofTitle(lineLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("PROOF")
                .font(.caption2.weight(.semibold))
                .tracking(2.2)
                .foregroundStyle(Color.readingAccent)
            Text(title)
                .font(.headline.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(Color.readingForeground)
                .lineLimit(lineLimit)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var syncButton: some View {
        Button {
            syncLocked.toggle()
            if syncLocked, let selectedBlock {
                sourceRevealBlockID = selectedBlock.id
                setSourcePage(preferredSourcePage(for: selectedBlock))
            } else {
                sourceRevealBlockID = nil
            }
        } label: {
            Label(
                syncLocked ? "Linked" : "Unlinked",
                systemImage: syncLocked ? "link" : "link.badge.plus")
                .font(.callout.weight(.semibold))
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(syncLocked ? Color.readingAccent : Color.readingMuted)
        .accessibilityLabel(syncLocked ? "Unlock source synchronization" : "Link source and text")
        .accessibilityValue(syncLocked ? "Linked by page and selected passage" : "Panes move independently")
        .help(syncLocked
              ? "Keep the reading text near the visible PDF page"
              : "Let the PDF and reading text move independently")
        .accessibilityIdentifier("pdf-proof.sync")
    }

    private var reviewStatus: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(unresolvedCount == 0 ? "Ready" : "\(unresolvedCount) to review")
                .font(.caption.weight(.semibold))
                .foregroundStyle(unresolvedCount == 0 ? Color.readingAccent : Color.readingMuted)
            Text(isRevision ? "Close discards changes" : "You can return later")
                .font(.caption2)
                .foregroundStyle(Color.readingMuted.opacity(0.8))
        }
        .accessibilityElement(children: .combine)
    }

    private var approveButton: some View {
        Button("Sections", action: onApprove)
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.readingOnAccent)
            .padding(.horizontal, 15)
            .frame(minHeight: 44)
            .background(Color.readingAccent, in: Capsule())
            .buttonStyle(.plain)
            .disabled(orderedBlocks.allSatisfy {
                $0.isExcluded || $0.readingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
            .accessibilityLabel("Approve proof and review sections")
            .accessibilityIdentifier("pdf-proof.approve")
    }

    private var compactPicker: some View {
        Picker("Proof pane", selection: compactPaneBinding) {
            ForEach(CompactPane.allCases, id: \.self) { pane in
                Text(pane.rawValue).tag(pane)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.readingBackground)
        .accessibilityIdentifier("pdf-proof.pane-picker")
    }

    private var sourcePane: some View {
        VStack(spacing: 0) {
            paneBar(label: "ORIGINAL", systemImage: "doc.richtext") {
                PDFPageNavigator(pageIndex: pageIndexBinding, pageCount: pageCount, showsScrubber: false)
            }

            PDFSourceViewer(
                url: sourceURL,
                pageIndex: pageIndexBinding,
                password: sourcePassword,
                highlights: highlights,
                focusedHighlightID: syncLocked && sourceRevealBlockID == selectedBlockID
                    ? highlights.first?.id
                    : nil,
                accessibilityIdentifier: "pdf-proof.source",
                onPageTap: { point in sourceTapped(point) })
                .background(Color(uiColor: .secondarySystemBackground))
        }
    }

    private var parsedPane: some View {
        VStack(spacing: 0) {
            paneBar(label: "READING TEXT", systemImage: "text.alignleft") {
                Picker("Text view", selection: parsedModeBinding) {
                    ForEach(ParsedMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 132, idealWidth: 176, maxWidth: 176)
                .accessibilityIdentifier("pdf-proof.text-mode")
            }

            filterBar

            if contentCache.visibleReferences.isEmpty {
                ContentUnavailableView(
                    "Nothing in this filter",
                    systemImage: "checkmark.circle",
                    description: Text("Try All to see every extracted block."))
                    .foregroundStyle(Color.readingMuted)
            } else {
                GeometryReader { viewport in
                    ScrollViewReader { proxy in
                        trackParsedScrollIntent {
                            ScrollView {
                                LazyVStack(spacing: 10) {
                                    ForEach(contentCache.visibleReferences) { reference in
                                        if let block = contentCache.block(at: reference.index) {
                                            PDFProofBlockCard(
                                                block: block,
                                                isSelected: selectedBlockID == block.id,
                                                mode: parsedMode,
                                                hasUnresolvedFlags: contentCache.hasUnresolvedFlags(blockID: block.id),
                                                showsNeighborActions: filter == .all,
                                                canMoveEarlier: reference.index > 0,
                                                canMoveLater: reference.index < orderedBlocks.count - 1,
                                                canMergeWithNext: reference.index < orderedBlocks.count - 1,
                                                onSelect: { select(block, driveSource: true) },
                                                onUpdate: onUpdateBlock,
                                                onMove: { delta in onMoveBlock(block, delta) },
                                                onMergeWithNext: { onMergeWithNext(block) },
                                                onSplit: { onSplitBlock(block) },
                                                onFlag: { kind in onFlag(block, kind) },
                                                onResolveFlags: { onResolveFlags(block) },
                                                onReOCR: { onReOCR(block) })
                                                .id(block.id)
                                                .background {
                                                    GeometryReader { rowGeometry in
                                                        Color.clear.preference(
                                                            key: PDFProofBlockPositionKey.self,
                                                            value: [block.id: rowGeometry.frame(in: .named("pdf-proof-scroll")).midY])
                                                    }
                                                }
                                        }
                                    }
                                }
                                .scrollTargetLayout()
                                .padding(14)
                            }
                            .scrollPosition(id: $parsedViewportBlockID, anchor: .center)
                        }
                        .coordinateSpace(name: "pdf-proof-scroll")
                        .onPreferenceChange(PDFProofBlockPositionKey.self) { positions in
                            parsedPositionsChanged(positions, viewportHeight: viewport.size.height)
                        }
                        .onAppear {
                            guard let blockID = parsedScrollRequest ?? restorableParsedBlockID() else { return }
                            parsedScrollRequest = blockID
                            scrollParsedPane(to: blockID, using: proxy)
                        }
                        .onChange(of: parsedScrollRequest) { _, blockID in
                            guard let blockID else { return }
                            scrollParsedPane(to: blockID, using: proxy)
                        }
                        .onChange(of: parsedViewportBlockID) { _, blockID in
                            guard #unavailable(iOS 18.0) else { return }
                            parsedViewportSelectionChanged(blockID)
                        }
                    }
                }
            }
        }
    }

    private func paneBar<Trailing: View>(
        label: String,
        systemImage: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                paneLabel(label, systemImage: systemImage)
                Spacer(minLength: 8)
                trailing()
            }

            VStack(alignment: .leading, spacing: 4) {
                paneLabel(label, systemImage: systemImage)
                trailing()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .background(Color.readingSurface.opacity(0.62))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.readingBorder).frame(height: 1)
        }
    }

    private func paneLabel(_ label: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.readingAccent)
            Text(label)
                .font(.caption2.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(Color.readingMuted)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                ForEach(Filter.allCases, id: \.self) { value in
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) { filter = value }
                    } label: {
                        Text(value.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(filter == value ? Color.readingForeground : Color.readingMuted)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 44)
                            .background(
                                filter == value ? Color.readingAccent.opacity(0.14) : Color.clear,
                                in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == value ? .isSelected : [])
                    .accessibilityLabel("Show \(value.rawValue.lowercased()) blocks")
                }
                Spacer(minLength: 0)
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.readingBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.readingBorder).frame(height: 1)
        }
        .accessibilityIdentifier("pdf-proof.filters")
    }

    @ViewBuilder
    private func trackParsedScrollIntent<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        if #available(iOS 18.0, *) {
            content()
                .onScrollPhaseChange { _, phase in
                    parsedScrollPhaseChanged(phase)
                }
        } else {
            content()
                .simultaneousGesture(
                    DragGesture(minimumDistance: 3)
                        .onChanged { _ in beginParsedUserScroll() }
                        .onEnded { _ in scheduleParsedUserScrollEnd() })
        }
    }

    @available(iOS 18.0, *)
    private func parsedScrollPhaseChanged(_ phase: ScrollPhase) {
        parsedUserScrollEndTask?.cancel()
        parsedUserScrollEndTask = nil

        guard phase != .idle else {
            parsedUserIsScrolling = false
            return
        }

        // SwiftUI reports accessibility scroll actions as animations. Our own
        // scroll-to-selection animation is distinguished by the suppression id.
        guard phase != .animating || parsedScrollSuppressionID == nil else { return }
        parsedUserIsScrolling = true
        if phase != .animating {
            cancelParsedScrollSuppression()
        }
    }

    private func select(_ block: DocumentBlock, driveSource: Bool) {
        if selectedBlockID != block.id {
            selectedBlockID = block.id
        }
        parsedAnchorBlockID = block.id
        if driveSource, syncLocked {
            sourceRevealBlockID = block.id
            setSourcePage(preferredSourcePage(for: block))
        }
    }

    private func sourcePageChanged(_ page: Int) {
        // A filter is a promise about the parsed pane: source navigation must
        // never silently select a hidden block outside that promise.
        let visible = visibleBlocks
        let match: DocumentBlock?
        if let selectedBlock,
           visible.contains(where: { $0.id == selectedBlock.id }),
           pageDistance(from: selectedBlock, to: page) == 0 {
            match = selectedBlock
        } else {
            match = visible.min(by: {
                pageDistance(from: $0, to: page) < pageDistance(from: $1, to: page)
            })
        }
        guard let match else { return }
        sourceRevealBlockID = nil
        selectedBlockID = match.id
        parsedAnchorBlockID = match.id
        parsedScrollRequest = match.id
    }

    private func sourceTapped(_ point: PDFSourcePoint) {
        guard syncLocked else { return }
        sourceRevealBlockID = nil
        // The tap callback resolves the exact block before PDFKit publishes its
        // page binding. Suppress that later page echo so it cannot replace the
        // exact hit with the first/nearest block on the same page.
        if pageIndex != point.pageIndex {
            programmaticSourcePage = point.pageIndex
        }
        let candidates = visibleBlocks.filter { block in
            block.sourceRegions.contains { region in
                region.pageIndex == point.pageIndex && region.rects.contains { rect in
                    point.x >= rect.x && point.x <= rect.x + rect.width &&
                    point.y >= rect.y && point.y <= rect.y + rect.height
                }
            }
        }
        guard let match = candidates.max(by: { $0.extractionConfidence < $1.extractionConfidence }) else {
            sourcePageChanged(point.pageIndex)
            return
        }
        selectedBlockID = match.id
        parsedAnchorBlockID = match.id
        parsedScrollRequest = match.id
    }

    private func parsedPositionsChanged(_ positions: [String: CGFloat], viewportHeight: CGFloat) {
        guard parsedUserIsScrolling, !positions.isEmpty else { return }
        // `scrollTo` emits every intermediate geometry frame while animating.
        // Treat those frames as an acknowledgement of source-side navigation,
        // not as fresh user intent, or the panes can chase each other forever.
        guard parsedScrollSuppressionID == nil else { return }
        let center = max(1, viewportHeight) / 2
        guard let id = positions.min(by: { abs($0.value - center) < abs($1.value - center) })?.key,
              let block = contentCache.visibleBlock(id: id) else { return }
        parsedAnchorBlockID = id
        guard id != selectedBlockID else { return }
        selectedBlockID = id
        guard syncLocked else { return }
        sourceRevealBlockID = id
        setSourcePage(preferredSourcePage(for: block))
    }

    /// iOS 17 has no scroll-phase callback. A target-position binding still
    /// reports touch, pointer-wheel, keyboard, and VoiceOver scrolling, so the
    /// supported baseline keeps the same semantic source/text link. Programmatic
    /// source reveals are ignored while their suppression token is active.
    private func parsedViewportSelectionChanged(_ blockID: String?) {
        guard parsedScrollSuppressionID == nil,
              let blockID,
              let block = contentCache.visibleBlock(id: blockID)
        else { return }
        parsedAnchorBlockID = blockID
        guard selectedBlockID != blockID else { return }
        selectedBlockID = blockID
        guard syncLocked else { return }
        sourceRevealBlockID = blockID
        setSourcePage(preferredSourcePage(for: block))
    }

    private func beginParsedUserScroll() {
        parsedUserScrollEndTask?.cancel()
        parsedUserScrollEndTask = nil
        parsedUserIsScrolling = true
        cancelParsedScrollSuppression()
    }

    private func scheduleParsedUserScrollEnd() {
        parsedUserScrollEndTask?.cancel()
        parsedUserScrollEndTask = Task { @MainActor in
            // Keep following ordinary deceleration briefly, then stop treating
            // keyboard/layout geometry changes as reader scroll intent.
            try? await Task.sleep(for: .milliseconds(1_200))
            guard !Task.isCancelled else { return }
            parsedUserIsScrolling = false
            parsedUserScrollEndTask = nil
        }
    }

    private func scrollParsedPane(to blockID: String, using proxy: ScrollViewProxy) {
        // A source-side selection can happen while the compact Reading pane is
        // not mounted. Wait one layout turn when it appears, then clear the
        // request only after its eventual consumer has issued the scroll.
        DispatchQueue.main.async {
            guard parsedScrollRequest == blockID else { return }
            beginParsedScrollSuppression(for: blockID)
            withAnimation(.easeOut(duration: 0.22)) {
                proxy.scrollTo(blockID, anchor: .center)
            }
            parsedAnchorBlockID = blockID
            parsedScrollRequest = nil
        }
    }

    private func beginParsedScrollSuppression(for blockID: String) {
        parsedScrollReleaseTask?.cancel()
        parsedScrollGeneration += 1
        let generation = parsedScrollGeneration
        parsedScrollSuppressionID = blockID
        parsedScrollReleaseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled, parsedScrollGeneration == generation else { return }
            parsedScrollSuppressionID = nil
            parsedScrollReleaseTask = nil
        }
    }

    private func cancelParsedScrollSuppression() {
        guard parsedScrollSuppressionID != nil else { return }
        parsedScrollReleaseTask?.cancel()
        parsedScrollReleaseTask = nil
        parsedScrollSuppressionID = nil
        parsedScrollGeneration += 1
    }

    private func preferredSourcePage(for block: DocumentBlock) -> Int {
        let regionPages = Array(Set(block.sourceRegions.map(\.pageIndex))).sorted()
        if regionPages.contains(pageIndex) { return pageIndex }
        return regionPages.min(by: { abs($0 - pageIndex) < abs($1 - pageIndex) })
            ?? min(max(pageIndex, block.pageStart), block.pageEnd)
    }

    private func pageDistance(from block: DocumentBlock, to page: Int) -> Int {
        if block.sourceRegions.contains(where: { $0.pageIndex == page }) { return 0 }
        if page >= block.pageStart, page <= block.pageEnd { return 0 }
        let regionDistance = block.sourceRegions.map { abs($0.pageIndex - page) }.min()
        let rangeDistance = min(abs(block.pageStart - page), abs(block.pageEnd - page))
        return min(regionDistance ?? Int.max, rangeDistance)
    }

    private func setSourcePage(_ proposedPage: Int) {
        let destination = min(max(0, proposedPage), max(0, pageCount - 1))
        guard pageIndex != destination else {
            programmaticSourcePage = nil
            return
        }
        programmaticSourcePage = destination
        pageIndex = destination
    }

    private func keepSelectionInsideCurrentFilter() {
        let visible = visibleBlocks
        let preferredSelection = selectedBlockID ?? parsedAnchorBlockID
        let reconciledID = Self.reconciledSelection(
            preferredSelection,
            visibleBlockIDs: visible.map(\.id))
        guard let reconciledID else {
            selectedBlockID = nil
            sourceRevealBlockID = nil
            parsedScrollRequest = nil
            cancelParsedScrollSuppression()
            return
        }
        guard let reconciledBlock = visible.first(where: { $0.id == reconciledID }) else { return }
        guard reconciledID != selectedBlockID else { return }
        selectedBlockID = reconciledID
        parsedAnchorBlockID = reconciledID
        parsedScrollRequest = reconciledID
        if syncLocked {
            sourceRevealBlockID = reconciledID
            setSourcePage(preferredSourcePage(for: reconciledBlock))
        }
    }

    private func restorableParsedBlockID() -> String? {
        if let parsedAnchorBlockID,
           contentCache.visibleBlock(id: parsedAnchorBlockID) != nil {
            return parsedAnchorBlockID
        }
        if let selectedBlockID,
           contentCache.visibleBlock(id: selectedBlockID) != nil {
            return selectedBlockID
        }
        return contentCache.visibleReferences.first?.id
    }

    private func restoreParsedAnchor() {
        guard let blockID = restorableParsedBlockID(),
              let block = contentCache.visibleBlock(id: blockID) else { return }
        parsedAnchorBlockID = blockID
        selectedBlockID = blockID
        parsedScrollRequest = blockID
        if syncLocked {
            sourceRevealBlockID = blockID
            setSourcePage(preferredSourcePage(for: block))
        }
    }

    static func reconciledSelection(
        _ selectedBlockID: String?,
        visibleBlockIDs: [String]
    ) -> String? {
        guard let first = visibleBlockIDs.first else { return nil }
        guard let selectedBlockID,
              visibleBlockIDs.contains(selectedBlockID) else { return first }
        return selectedBlockID
    }

    private func stableHighlightID(blockID: String, offset: Int) -> UUID {
        if offset == 0, let id = UUID(uuidString: blockID) { return id }
        let hash = TextHash.of("\(blockID):\(offset)")
        let suffix = String(hash.suffix(12))
        let padded = String(repeating: "0", count: max(0, 12 - suffix.count)) + suffix
        return UUID(uuidString: "00000000-0000-0000-0000-\(padded)") ?? UUID()
    }
}

private struct PDFProofVisibleBlock: Identifiable, Equatable {
    let id: String
    let index: Int
}

/// Reference cache for Proof's scroll hot path. Coordinator blocks already obey
/// ordinal order; selection/geometry updates therefore need O(1) lookup rather
/// than repeatedly sorting every block and scanning every flag during a frame.
@MainActor
private final class PDFProofContentCache {
    private var contentRevision = Int.min
    private var structureRevision = Int.min
    private var filter: PDFProofFilter?
    private var indexByID: [String: Int] = [:]
    private var visibleIDSet: Set<String> = []
    private var unresolvedFlagBlockIDs: Set<String> = []

    private(set) var blocks: [DocumentBlock] = []
    private(set) var visibleReferences: [PDFProofVisibleBlock] = []
    private(set) var visibleBlockIDs: [String] = []
    private(set) var unresolvedCount = 0

    func update(
        blocks: [DocumentBlock],
        flags: [DocumentFlag],
        filter: PDFProofFilter,
        contentRevision: Int,
        structureRevision: Int
    ) {
        if self.contentRevision != contentRevision {
            self.blocks = blocks
            self.contentRevision = contentRevision
        }
        guard self.structureRevision != structureRevision || self.filter != filter else { return }

        self.structureRevision = structureRevision
        self.filter = filter
        indexByID = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($0.element.id, $0.offset) })
        unresolvedFlagBlockIDs = Set(flags.compactMap { flag in
            flag.status == .unresolved ? flag.blockId : nil
        })

        visibleReferences = blocks.enumerated().compactMap { index, block in
            let isVisible: Bool = switch filter {
            case .all:
                true
            case .review:
                block.reviewStatus == .needsReview
                    || (block.reviewStatus != .reviewed && block.extractionConfidence < 0.78)
            case .flagged:
                unresolvedFlagBlockIDs.contains(block.id)
            }
            return isVisible ? PDFProofVisibleBlock(id: block.id, index: index) : nil
        }
        visibleBlockIDs = visibleReferences.map(\.id)
        visibleIDSet = Set(visibleBlockIDs)
        unresolvedCount = blocks.reduce(into: 0) { count, block in
            guard !block.isExcluded else { return }
            if block.reviewStatus == .needsReview
                || (block.reviewStatus != .reviewed && block.extractionConfidence < 0.78)
                || unresolvedFlagBlockIDs.contains(block.id) {
                count += 1
            }
        }
    }

    func block(at index: Int) -> DocumentBlock? {
        blocks.indices.contains(index) ? blocks[index] : nil
    }

    func block(id: String) -> DocumentBlock? {
        indexByID[id].flatMap(block(at:))
    }

    func visibleBlock(id: String) -> DocumentBlock? {
        guard visibleIDSet.contains(id) else { return nil }
        return block(id: id)
    }

    func hasUnresolvedFlags(blockID: String) -> Bool {
        unresolvedFlagBlockIDs.contains(blockID)
    }
}

private struct PDFProofBlockCard: View {
    let block: DocumentBlock
    let isSelected: Bool
    let mode: PDFProofView.ParsedMode
    let hasUnresolvedFlags: Bool
    let showsNeighborActions: Bool
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    let canMergeWithNext: Bool
    let onSelect: () -> Void
    let onUpdate: (DocumentBlock) -> Void
    let onMove: (Int) -> Void
    let onMergeWithNext: () -> Void
    let onSplit: () -> Void
    let onFlag: (DocumentFlagKind) -> Void
    let onResolveFlags: () -> Void
    let onReOCR: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var editorLineHeight: CGFloat = 22

    private var editableText: Binding<String> {
        Binding(
            get: { block.readingText },
            set: { value in
                var edited = block
                edited.readingText = value
                edited.updatedAt = Date()
                onUpdate(edited)
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                blockKindMenu

                Text(visualPageLabel)
                    .font(.caption2.weight(.medium))
                    .fontDesign(.monospaced)
                    .foregroundStyle(Color.readingMuted)

                if block.reviewStatus != .reviewed && block.extractionConfidence < 0.78 {
                    Label("Check", systemImage: "eye")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.readingAccent)
                }

                if hasUnresolvedFlags {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.8))
                        .accessibilityLabel("Flagged")
                }

                Spacer()
                actionsMenu
            }

            if block.isExcluded {
                Text(block.readingText.isEmpty ? "Empty block" : block.readingText)
                    .font(.body)
                    .foregroundStyle(Color.readingMuted)
                    .lineLimit(3)
                    .strikethrough()
            } else if mode == .markdown {
                Text(markdownRepresentation)
                    .font(.callout)
                    .fontDesign(.monospaced)
                    .foregroundStyle(Color.readingForeground.opacity(0.88))
                    .textSelection(.enabled)
            } else {
                TextEditor(text: editableText)
                    .font(block.kind == .heading ? .headline.weight(.semibold) : .body)
                    .fontDesign(block.kind == .heading ? .serif : .default)
                    .foregroundStyle(Color.readingForeground)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: editorHeight)
                    .accessibilityLabel("Reading text on \(spokenPageLabel)")
            }

        }
        .padding(14)
        .background(
            isSelected ? Color.readingAccent.opacity(0.085) : Color.readingSurface.opacity(0.64),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule().fill(Color.readingAccent).frame(width: 3).padding(.vertical, 10)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
            .stroke(isSelected ? Color.readingAccent.opacity(0.34) : Color.readingBorder, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .onTapGesture(perform: onSelect)
        .opacity(block.isExcluded ? 0.62 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(block.kind.proofLabel) block, \(spokenPageLabel)")
        .accessibilityValue(accessibilityStatus)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: Text("Show this block in the source"), onSelect)
        .accessibilityIdentifier("pdf-proof.block.\(block.id)")
    }

    private var editorHeight: CGFloat {
        let maximumLines = dynamicTypeSize.isAccessibilitySize ? 16 : 10
        let lines = max(
            2,
            min(
                maximumLines,
                block.readingText.components(separatedBy: "\n").count
                    + block.readingText.count / (dynamicTypeSize.isAccessibilitySize ? 36 : 72)))
        return CGFloat(lines) * editorLineHeight + 10
    }

    private var accessibilityStatus: String {
        var values: [String] = []
        if isSelected { values.append("Selected") }
        if block.isExcluded { values.append("Excluded from reading") }
        if block.reviewStatus == .needsReview
            || (block.reviewStatus != .reviewed && block.extractionConfidence < 0.78) {
            values.append("Needs review")
        }
        if hasUnresolvedFlags { values.append("Flagged") }
        return values.isEmpty ? "Included in reading" : values.joined(separator: ", ")
    }

    private var blockKindMenu: some View {
        Menu {
            ForEach(DocumentBlockKind.allCases, id: \.self) { kind in
                Button {
                    var edited = block
                    edited.kind = kind
                    edited.headingLevel = kind == .heading ? (edited.headingLevel ?? 1) : nil
                    edited.reviewStatus = .reviewed
                    edited.updatedAt = Date()
                    onUpdate(edited)
                } label: {
                    if block.kind == kind {
                        Label(kind.proofLabel, systemImage: "checkmark")
                    } else {
                        Text(kind.proofLabel)
                    }
                }
            }

            if block.kind == .heading {
                Divider()
                ForEach(1...6, id: \.self) { level in
                    Button("Heading level \(level)") {
                        var edited = block
                        edited.headingLevel = level
                        edited.updatedAt = Date()
                        onUpdate(edited)
                    }
                }
            }
        } label: {
            Text(block.kind.proofLabel.uppercased())
                .font(.caption2.weight(.bold))
                .tracking(1)
                .foregroundStyle(Color.readingAccent)
                .padding(.horizontal, 4)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Block type: \(block.kind.proofLabel)")
    }

    private var actionsMenu: some View {
        Menu {
            if block.reviewStatus != .reviewed {
                Button("Mark reviewed", systemImage: "checkmark.circle") {
                    markReviewed()
                }
                Divider()
            }
            Button(block.isExcluded ? "Include in reading" : "Exclude from reading",
                   systemImage: block.isExcluded ? "eye" : "eye.slash") {
                var edited = block
                edited.isExcluded.toggle()
                edited.reviewStatus = .reviewed
                edited.updatedAt = Date()
                onUpdate(edited)
            }
            Button("Reset extracted text", systemImage: "arrow.uturn.backward") {
                var edited = block
                edited.readingText = block.extractedText
                edited.reviewStatus = .unreviewed
                edited.updatedAt = Date()
                onUpdate(edited)
            }
            if block.sourceRegions.count == 1 && block.readingText == block.extractedText {
                Button("Re-scan this region", systemImage: "viewfinder", action: onReOCR)
            }

            if hasUnresolvedFlags {
                Button("Mark flags resolved", systemImage: "checkmark.circle", action: onResolveFlags)
            }

            if showsNeighborActions {
                Divider()
                Button("Move earlier", systemImage: "arrow.up") { onMove(-1) }
                    .disabled(!canMoveEarlier)
                Button("Move later", systemImage: "arrow.down") { onMove(1) }
                    .disabled(!canMoveLater)
            }
            Divider()
            Button("Split block", systemImage: "rectangle.split.2x1", action: onSplit)
                .disabled(!canSplitBlock)
            if showsNeighborActions {
                Button("Merge with next", systemImage: "rectangle.portrait.on.rectangle.portrait", action: onMergeWithNext)
                    .disabled(!canMergeWithNext)
            }

            Divider()
            Menu("Flag a problem", systemImage: "flag") {
                Button("Reading order") { onFlag(.readingOrder) }
                Button("Missing text") { onFlag(.missingText) }
                Button("Garbled text") { onFlag(.garbledText) }
                Button("Formatting") { onFlag(.formatting) }
                Button("Complex layout") { onFlag(.complexLayout) }
                Button("Other") { onFlag(.other) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.readingMuted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for \(block.kind.proofLabel) on \(spokenPageLabel)")
    }

    private func markReviewed() {
        var edited = block
        edited.reviewStatus = .reviewed
        edited.updatedAt = Date()
        onUpdate(edited)
    }

    private var visualPageLabel: String {
        block.pageStart == block.pageEnd
            ? "p. \(block.pageStart + 1)"
            : "pp. \(block.pageStart + 1)–\(block.pageEnd + 1)"
    }

    private var spokenPageLabel: String {
        block.pageStart == block.pageEnd
            ? "page \(block.pageStart + 1)"
            : "pages \(block.pageStart + 1) through \(block.pageEnd + 1)"
    }

    private var canSplitBlock: Bool {
        guard block.readingText == block.extractedText else { return false }
        let text = block.readingText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count >= 4 && text.contains(where: { ".!?\n".contains($0) })
    }

    private var markdownRepresentation: String {
        switch block.kind {
        case .heading:
            return String(repeating: "#", count: block.headingLevel ?? 1) + " " + block.readingText
        case .listItem:
            return "- " + block.readingText
        case .quote:
            return "> " + block.readingText
        case .equation:
            return "$$\n\(block.readingText)\n$$"
        case .table, .figure, .placeholder:
            return "[\(block.kind.proofLabel): \(block.readingText)]"
        case .paragraph, .caption, .footnote, .pageBreak:
            return block.readingText
        }
    }
}

private struct PDFProofBlockPositionKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private extension DocumentBlockKind {
    var proofLabel: String {
        switch self {
        case .heading: "Heading"
        case .paragraph: "Paragraph"
        case .listItem: "List item"
        case .quote: "Quote"
        case .equation: "Equation"
        case .table: "Table"
        case .figure: "Figure"
        case .caption: "Caption"
        case .footnote: "Footnote"
        case .pageBreak: "Page break"
        case .placeholder: "Source placeholder"
        }
    }
}
