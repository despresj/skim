import SwiftUI

struct PDFImportFlowView: View {
    @Bindable var coordinator: PDFImportCoordinator
    let defaultWPM: Int

    @Environment(\.scenePhase) private var scenePhase
    @State private var password = ""
    @State private var proofWorkspace = PDFProofWorkspaceState()
    @FocusState private var passwordFocused: Bool

    var body: some View {
        Group {
            switch coordinator.stage {
            case .idle, .sourceChoice:
                PDFImportEntryView(
                    onFile: coordinator.importFile,
                    onLink: coordinator.importLink,
                    onCancel: coordinator.requestClose)

            case .staging:
                PDFImportProgressView(
                    title: "Bringing the source in",
                    detail: "Skim is making a private local copy so the original stays available for Proof and Source Lens.",
                    fraction: nil,
                    pageLabel: nil,
                    canCancel: true,
                    onCancel: coordinator.cancelCurrentWork)

            case .downloading(let progress):
                PDFImportProgressView(
                    title: "Bringing the source in",
                    detail: "Downloading this public PDF directly to Skim. It is not sent through an OCR service.",
                    fraction: progress.fractionCompleted,
                    pageLabel: downloadLabel(progress),
                    canCancel: true,
                    onCancel: coordinator.cancelCurrentWork)

            case .extracting(let progress):
                extractionProgress(progress)

            case .passwordRequired(let message):
                passwordView(message: message)

            case .proof:
                if let document = coordinator.document,
                   let sourceURL = coordinator.sourceURL {
                    PDFProofView(
                        title: document.title,
                        sourceURL: sourceURL,
                        sourcePassword: coordinator.sourceViewingPassword,
                        pageCount: coordinator.pageCount,
                        blocks: coordinator.blocks,
                        flags: coordinator.flags,
                        contentRevision: coordinator.proofContentRevision,
                        structureRevision: coordinator.proofStructureRevision,
                        isRevision: coordinator.isRevisingReadyDocument,
                        isWorking: coordinator.isProofWorking,
                        workspace: proofWorkspace,
                        onUpdateBlock: coordinator.updateBlock,
                        onMoveBlock: coordinator.moveBlock,
                        onMergeWithNext: coordinator.mergeBlockWithNext,
                        onSplitBlock: coordinator.splitBlock,
                        onFlag: coordinator.flagBlock,
                        onResolveFlags: coordinator.resolveFlags,
                        onReOCR: coordinator.reOCR,
                        onApprove: coordinator.prepareSections,
                        onCancel: coordinator.requestClose)
                } else {
                    invalidSession
                }

            case .sectionReview:
                if let document = coordinator.document {
                    PDFSectionReviewView(
                        documentTitle: document.title,
                        pageCount: coordinator.pageCount,
                        blocks: coordinator.blocks,
                        defaultWPM: defaultWPM,
                        isRevision: coordinator.isRevisingReadyDocument,
                        sections: $coordinator.sectionPlans,
                        onBack: coordinator.returnToProof,
                        onFinish: coordinator.beginFinalization,
                        onCancel: coordinator.requestClose)
                } else {
                    invalidSession
                }

            case .finishing:
                PDFImportProgressView(
                    title: "Stitching the reading path",
                    detail: "Saving the approved text, its stopping points, and the thread back to every source page.",
                    fraction: nil,
                    pageLabel: nil,
                    canCancel: false,
                    onCancel: {})

            case .deleting:
                PDFImportProgressView(
                    title: "Removing this import",
                    detail: "Deleting the retained PDF, checkpoints, Proof edits, and flags from Skim.",
                    fraction: nil,
                    pageLabel: nil,
                    canCancel: false,
                    onCancel: {})

            case .failure(let failure):
                PDFImportFailureView(
                    title: failure.title,
                    message: failure.message,
                    recovery: failure.recovery,
                    retryLabel: failure.canRetry ? "Try again" : nil,
                    onRetry: coordinator.retry,
                    onChooseAnother: coordinator.discardAndChooseAnother,
                    onCancel: coordinator.requestClose)

            case .recovery(let document):
                recoveryView(document)
            }
        }
        .confirmationDialog(
            "What should happen to this import?",
            isPresented: $coordinator.showingDiscardConfirmation,
            titleVisibility: .visible
        ) {
            if coordinator.canKeepForLater {
                Button("Keep for later") { coordinator.keepForLater() }
            }
            Button("Delete import", role: .destructive) { coordinator.discardImport() }
            Button("Continue importing", role: .cancel) {}
        } message: {
            if coordinator.canKeepForLater {
                Text("Keeping it preserves the local PDF, completed pages, Proof edits, and flags.")
            } else {
                Text("The PDF has not reached Skim’s private local storage yet, so there is nothing durable to keep.")
            }
        }
        .confirmationDialog(
            "Delete this import and choose another PDF?",
            isPresented: $coordinator.showingReplaceConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete import", role: .destructive) {
                coordinator.confirmDiscardAndChooseAnother()
            }
            Button("Keep this import", role: .cancel) {}
        } message: {
            Text("This removes the retained PDF, checkpoints, Proof edits, and flags before opening the chooser.")
        }
        .alert(
            coordinator.proofNotice?.title ?? "Proof update",
            isPresented: Binding(
                get: { coordinator.proofNotice != nil },
                set: { isPresented in
                    if !isPresented { coordinator.dismissProofNotice() }
                }
            )
        ) {
            Button("OK") { coordinator.dismissProofNotice() }
        } message: {
            Text(coordinator.proofNotice?.message ?? "")
        }
        .onChange(of: coordinator.document?.id) { oldID, newID in
            if oldID != newID { proofWorkspace.reset() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { coordinator.flushPendingEdits() }
        }
        .accessibilityAction(.escape) {
            guard allowsEscapeDismissal else { return }
            coordinator.requestClose()
        }
    }

    private func extractionProgress(_ progress: PDFImportProgress) -> some View {
        let presentation: (String, String, String?) = switch progress.stage {
        case .inspecting:
            (
                "Opening the source",
                "Checking permissions, page count, and whether the PDF already carries readable text.",
                nil)
        case .extracting:
            (
                "Finding the reading thread",
                "Embedded text stays authoritative. Pages that need help are being read locally with Vision OCR.",
                progress.totalPages > 0
                    ? "PAGE \(min(progress.completedPages + 1, progress.totalPages)) OF \(progress.totalPages)"
                    : nil)
        case .finalizing:
            (
                "Checking the order",
                "Marking repeated headers, uncertain reading order, and places that deserve your eye in Proof.",
                progress.totalPages > 0 ? "\(progress.totalPages) PAGES" : nil)
        }
        return PDFImportProgressView(
            title: presentation.0,
            detail: presentation.1,
            fraction: progress.stage == .inspecting ? nil : progress.fractionCompleted,
            pageLabel: presentation.2,
            canCancel: true,
            onCancel: coordinator.cancelCurrentWork)
    }

    private var allowsEscapeDismissal: Bool {
        guard !coordinator.isProofWorking else { return false }
        switch coordinator.stage {
        case .finishing, .deleting:
            return false
        default:
            return true
        }
    }

    private func passwordView(message: String) -> some View {
        ZStack {
            ReadingCanvas()
            ScrollView {
                VStack(spacing: 0) {
                    Image(systemName: "lock.doc")
                        .font(.title.weight(.medium))
                        .foregroundStyle(Color.readingAccent)
                        .frame(width: 78, height: 78)
                        .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .stroke(Color.readingBorder, lineWidth: 1))
                        .accessibilityHidden(true)

                    Text("Unlock this source")
                        .font(.title.bold())
                        .fontDesign(.serif)
                        .foregroundStyle(Color.readingForeground)
                        .multilineTextAlignment(.center)
                        .padding(.top, 24)
                        .accessibilityAddTraits(.isHeader)

                    Text(message)
                        .font(.body)
                        .foregroundStyle(Color.readingMuted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.top, 9)

                    SecureField("PDF password", text: $password)
                        .textContentType(.password)
                        .focused($passwordFocused)
                        .submitLabel(.continue)
                        .onSubmit(submitPassword)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .foregroundStyle(Color.readingForeground)
                        .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16)
                            .stroke(passwordFocused ? Color.readingAccent.opacity(0.7) : Color.readingBorder, lineWidth: 1))
                        .padding(.top, 26)
                        .accessibilityIdentifier("pdf-import.password")

                    Button("Unlock locally", action: submitPassword)
                        .buttonStyle(PrimaryPillStyle())
                        .disabled(password.isEmpty)
                        .opacity(password.isEmpty ? 0.45 : 1)
                        .padding(.top, 12)
                        .accessibilityIdentifier("pdf-import.password-submit")

                    Text("The password is used only to open this local import and is never stored.")
                        .font(.caption)
                        .foregroundStyle(Color.readingMuted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 16)

                    Button("Cancel", action: coordinator.requestClose)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.readingMuted)
                        .frame(minHeight: 44)
                        .padding(.top, 12)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { passwordFocused = true }
    }

    private func recoveryView(_ document: ImportedDocument) -> some View {
        ZStack {
            ReadingCanvas()
            ScrollView {
                VStack(spacing: 0) {
                    Image(systemName: "arrow.clockwise.doc.on.clipboard")
                        .font(.title.weight(.medium))
                        .foregroundStyle(Color.readingAccent)
                        .accessibilityHidden(true)

                    Text("Continue where the source left off?")
                        .font(.title.bold())
                        .fontDesign(.serif)
                        .foregroundStyle(Color.readingForeground)
                        .multilineTextAlignment(.center)
                        .padding(.top, 24)
                        .accessibilityAddTraits(.isHeader)

                    Text(document.title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(Color.readingForeground)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 11)

                    Text(recoveryDetail(document))
                        .font(.body)
                        .foregroundStyle(Color.readingMuted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.top, 7)

                    Button("Continue import", action: coordinator.resumeRecovery)
                        .buttonStyle(PrimaryPillStyle())
                        .padding(.top, 28)
                        .accessibilityIdentifier("pdf-import.recovery-continue")

                    Button("Start with another PDF", action: coordinator.discardAndChooseAnother)
                        .buttonStyle(SecondaryPillStyle())
                        .padding(.top, 12)

                    Button("Keep it for later", action: coordinator.keepForLater)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.readingMuted)
                        .frame(minHeight: 44)
                        .padding(.top, 12)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityIdentifier("pdf-import.recovery")
    }

    private var invalidSession: some View {
        PDFImportFailureView(
            title: "The proofing session ended",
            message: "Skim could not restore the source for this import.",
            recovery: "Your existing reads were not changed.",
            retryLabel: nil,
            onRetry: {},
            onChooseAnother: coordinator.discardAndChooseAnother,
            onCancel: coordinator.requestClose)
    }

    private func submitPassword() {
        guard !password.isEmpty else { return }
        coordinator.submitPassword(password)
        password = ""
    }

    private func downloadLabel(_ progress: PDFDownloadProgress) -> String? {
        let received = ByteCountFormatter.string(fromByteCount: progress.receivedBytes, countStyle: .file)
        guard let expected = progress.expectedBytes else { return received.uppercased() }
        let total = ByteCountFormatter.string(fromByteCount: expected, countStyle: .file)
        return "\(received) OF \(total)".uppercased()
    }

    private func recoveryDetail(_ document: ImportedDocument) -> String {
        switch document.importState {
        case .proofing:
            return "The original PDF and your Proof edits are still here."
        case .sectioning:
            return "The source is proved and ready for its reading sections."
        case .provisional, .extracting:
            let pages = max(0, document.checkpointPage + 1)
            return pages == 0
                ? "The original PDF is still here and can restart locally."
                : "\(pages) pages are safely checkpointed. Skim will continue with the next one."
        case .ready, .failed, .cancelled:
            return "The source is still stored locally."
        }
    }
}
