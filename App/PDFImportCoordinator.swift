import Foundation
import CryptoKit
import Observation
@preconcurrency import PDFKit

struct PDFImportFailure: Equatable, Sendable {
    var title: String
    var message: String
    var recovery: String?
    var canRetry: Bool
}

struct PDFProofNotice: Identifiable, Equatable, Sendable {
    let id = UUID()
    var title: String
    var message: String
}

/// One local-first import session. This object deliberately sits beside the
/// reader rather than inside it: extraction can fail, pause, or last for minutes
/// without replacing the text currently carrying the reader's attention.
@MainActor
@Observable
final class PDFImportCoordinator {
    enum Stage: Equatable {
        case idle
        case sourceChoice
        case staging
        case downloading(PDFDownloadProgress)
        case extracting(PDFImportProgress)
        case passwordRequired(String)
        case proof
        case sectionReview
        case finishing
        case deleting
        case failure(PDFImportFailure)
        case recovery(ImportedDocument)
    }

    private(set) var isPresented = false
    private(set) var stage: Stage = .idle
    private(set) var document: ImportedDocument?
    private(set) var blocks: [DocumentBlock] = [] {
        didSet { proofContentRevision &+= 1 }
    }
    private(set) var flags: [DocumentFlag] = [] {
        didSet {
            proofContentRevision &+= 1
            proofStructureRevision &+= 1
        }
    }
    /// A cheap invalidation token for Proof's long-document view cache. Internal
    /// selection and scroll state can change without making the view sort and
    /// index tens of thousands of blocks again.
    private(set) var proofContentRevision = 0
    private(set) var proofStructureRevision = 0
    var sectionPlans: [PDFSectionPlan] = [] {
        didSet { scheduleSectionPlanPersistenceIfPossible() }
    }
    private(set) var sourceURL: URL?
    private(set) var pageCount = 0
    private(set) var outline: [PDFSectionHint] = []
    private(set) var isProofWorking = false
    private(set) var proofNotice: PDFProofNotice?
    private(set) var finishedDocumentID: String?
    private(set) var isRevisingReadyDocument = false
    var showingDiscardConfirmation = false
    var showingReplaceConfirmation = false

    private let store: SkimStore?
    private let extractionService: PDFImportService
    private let downloadService: PDFDownloadService
    private let sourceStager: PDFSourceStager
    private let documentsDirectory: URL?
    private var importTask: Task<Void, Never>?
    private var proofTask: Task<Void, Never>?
    private var finalizationTask: Task<Void, Never>?
    private var proofWorkID: UUID?
    private var pendingProofBlockSaves: [String: DocumentBlock] = [:]
    private var proofBlockSaveTasks: [String: Task<Void, Never>] = [:]
    private var sectionPlanSaveTask: Task<Void, Never>?
    private var hasPendingSectionPlanSave = false
    private var checkpointPages: [PDFPageExtraction] = []
    private var password: String?
    private var retryAction: (@MainActor () -> Void)?
    private var lastGoodState: PDFImportState = .provisional
    /// Cancellation is cooperative, so a superseded task can still cross an
    /// actor hop before it notices cancellation. Every callback carries this
    /// generation and is ignored once another import owns the coordinator.
    private var sessionID = UUID()

    /// Passwords are never persisted. This read-only projection exists solely so
    /// the native PDFKit source pane can unlock the already-authorized document
    /// for the lifetime of the active import sheet.
    var sourceViewingPassword: String? { password }

    private var persistentStorageAvailable: Bool {
        store != nil && documentsDirectory != nil
    }

    /// Staging and downloading do not yet own a durable local source. Offering
    /// “keep for later” there would create a recovery row that cannot resume.
    var canKeepForLater: Bool {
        guard let document, canonicalSourceURL(for: document) != nil else { return false }
        switch stage {
        case .extracting, .passwordRequired, .proof, .sectionReview, .failure, .recovery:
            return true
        case .idle, .sourceChoice, .staging, .downloading, .finishing, .deleting:
            return false
        }
    }

    init(
        store: SkimStore?,
        documentsDirectory: URL?,
        extractionService: PDFImportService = PDFImportService(),
        downloadService: PDFDownloadService = PDFDownloadService()
    ) {
        self.store = store
        self.extractionService = extractionService
        self.downloadService = downloadService
        let durableRoot = documentsDirectory?.standardizedFileURL
        self.documentsDirectory = durableRoot
        sourceStager = PDFSourceStager(
            root: durableRoot ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("Skim-PDF-Storage-Unavailable", isDirectory: true))
    }

    // MARK: Presentation and recovery

    func presentSourceChoice() {
        importTask?.cancel()
        beginNewSession()
        clearTransientState()
        isPresented = true
        guard persistentStorageAvailable else {
            fail(
                title: "PDF storage is unavailable",
                message: "Skim can still read pasted text, but it could not open its private document library.",
                recovery: "Free some device storage and relaunch Skim before importing a PDF.",
                canRetry: false)
            return
        }
        if let recoverable = try? store?.recoverableDocuments().first {
            document = recoverable
            lastGoodState = recoverable.importState
            sourceURL = canonicalSourceURL(for: recoverable)
            stage = .recovery(recoverable)
            return
        }
        stage = .sourceChoice
    }

    /// Called once at launch. An interrupted import is offered, never silently
    /// resumed behind the reader or discarded.
    func offerRecoveryIfNeeded() {
        guard !isPresented,
              let recoverable = try? store?.recoverableDocuments().first
        else { return }
        beginNewSession()
        document = recoverable
        lastGoodState = recoverable.importState
        sourceURL = canonicalSourceURL(for: recoverable)
        stage = .recovery(recoverable)
        isPresented = true
    }

    func resumeRecovery() {
        guard let document else { return }
        guard let resolvedSource = canonicalSourceURL(for: document) else {
            invalidateSource(
                document,
                message: "The retained PDF is missing from Skim’s private library.")
            fail(
                title: "The source moved",
                message: "Skim kept the proofing record but can no longer find its original PDF.",
                recovery: "Choose the PDF again to begin a new import.",
                canRetry: false)
            return
        }
        beginNewSession()
        let expectedSessionID = sessionID
        let expectedDocumentID = document.id
        stage = .staging
        importTask?.cancel()
        importTask = Task { [weak self] in
            guard let self else { return }
            let identity = await Self.verifyRetainedSource(
                at: resolvedSource,
                expectedSHA256: document.sourceFileHash,
                permitsMissingHash: document.checkpointPage < 0
                    && (document.importState == .provisional || document.importState == .extracting))
            guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
            resumeVerifiedRecovery(
                document,
                source: resolvedSource,
                identity: identity)
        }
    }

    /// Reopen the exact retained source and canonical blocks for a ready library
    /// document. Proof and section edits remain an isolated draft, while the
    /// existing child reads stay readable until the reader explicitly approves.
    func openProof(documentID: String) {
        let ready: ImportedDocument
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            guard let stored = try store.document(id: documentID),
                  stored.importState == .ready else { return }
            ready = stored
        } catch {
            beginNewSession()
            clearTransientState()
            isPresented = true
            fail(
                title: "The approved Proof can’t be opened",
                message: error.localizedDescription,
                recovery: "Your existing reads were not changed. Free storage or restore the library, then try again.",
                retry: { [weak self] in self?.openProof(documentID: documentID) })
            return
        }
        importTask?.cancel()
        beginNewSession()
        clearTransientState()
        document = ready
        lastGoodState = .ready
        isRevisingReadyDocument = true
        isPresented = true
        guard ready.sourceAvailability == .retained,
              let resolvedSource = canonicalSourceURL(for: ready) else {
            if ready.sourceAvailability == .retained {
                invalidateSource(
                    ready,
                    message: "The retained PDF is missing from Skim’s private library.")
            }
            fail(
                title: "The PDF source is unavailable",
                message: "This reading copy is safe, but Skim can no longer find its retained PDF source.",
                recovery: "The parsed sections remain available in your library.",
                canRetry: false)
            return
        }
        let expectedSessionID = sessionID
        stage = .staging
        importTask = Task { [weak self] in
            guard let self else { return }
            let identity = await Self.verifyRetainedSource(
                at: resolvedSource,
                expectedSHA256: ready.sourceFileHash,
                permitsMissingHash: false)
            guard sessionMatches(expectedSessionID, documentID: documentID) else { return }
            switch identity {
            case .verified:
                openVerifiedProof(ready, source: resolvedSource)
            case .mismatch:
                invalidateSource(
                    ready,
                    message: "The retained PDF was replaced by a different file.")
                fail(
                    title: "The PDF source changed",
                    message: "This reading copy is safe, but the retained file no longer matches the PDF it was parsed from.",
                    recovery: "Import the replacement as a new PDF so its text and page positions can be checked safely.",
                    canRetry: false)
            case .unverifiable:
                invalidateSource(
                    ready,
                    message: "The retained PDF has no saved identity hash.")
                fail(
                    title: "The PDF source can’t be verified",
                    message: "This reading copy is safe, but Skim can’t prove that its retained PDF is the file it was parsed from.",
                    recovery: "Import the PDF again to rebuild trustworthy text-to-page positions.",
                    canRetry: false)
            case .unreadable:
                invalidateSource(
                    ready,
                    message: "The retained PDF could not be read.")
                fail(
                    title: "The PDF can’t be reopened",
                    message: "This reading copy is safe, but its retained PDF source is unreadable.",
                    recovery: "The parsed sections remain available in your library.",
                    canRetry: false)
            }
        }
    }

    func keepForLater() {
        guard canKeepForLater else { return }
        guard flushPendingEdits() else { return }
        if isRevisingReadyDocument {
            close()
            return
        }
        importTask?.cancel()
        importTask = nil
        if let document {
            let retainedState: PDFImportState = switch stage {
            case .proof: .proofing
            case .sectionReview: .sectioning
            case .extracting: .extracting
            case .passwordRequired, .failure: lastGoodState
            case .recovery: document.importState
            default: .provisional
            }
            do {
                guard let store else {
                    throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
                }
                try store.updateDocumentState(
                    id: document.id,
                    state: retainedState,
                    checkpointPage: document.checkpointPage,
                    updatedAt: Date())
            } catch {
                fail(error, retry: { [weak self] in self?.keepForLater() })
                return
            }
        }
        close(preserveSession: true)
    }

    func requestClose() {
        if isRevisingReadyDocument {
            // Ready-document changes are an isolated in-memory revision. Closing
            // without Update Reads deliberately leaves the approved source map
            // and child reads untouched.
            close()
            return
        }
        guard document != nil else {
            close()
            return
        }
        showingDiscardConfirmation = true
    }

    func discardImport() {
        if isRevisingReadyDocument {
            close()
            return
        }
        importTask?.cancel()
        importTask = nil
        guard let discarded = document else {
            close()
            return
        }
        beginNewSession()
        let expectedSessionID = sessionID
        showingDiscardConfirmation = false
        stage = .deleting
        Task { [weak self] in
            guard let self else { return }
            do {
                try await deleteDocumentAndOwnedFiles(discarded)
                guard sessionMatches(expectedSessionID, documentID: discarded.id) else { return }
                close()
            } catch {
                guard sessionMatches(expectedSessionID, documentID: discarded.id) else { return }
                presentDeletionFailure(error, retry: { [weak self] in self?.discardImport() })
            }
        }
    }

    func discardAndChooseAnother() {
        if isRevisingReadyDocument {
            close()
            presentSourceChoice()
            return
        }
        guard document != nil else {
            presentSourceChoice()
            return
        }
        showingReplaceConfirmation = true
    }

    func confirmDiscardAndChooseAnother() {
        importTask?.cancel()
        importTask = nil
        guard let discarded = document else {
            presentSourceChoice()
            return
        }
        beginNewSession()
        let expectedSessionID = sessionID
        showingDiscardConfirmation = false
        showingReplaceConfirmation = false
        stage = .deleting
        Task { [weak self] in
            guard let self else { return }
            do {
                try await deleteDocumentAndOwnedFiles(discarded)
                guard sessionMatches(expectedSessionID, documentID: discarded.id) else { return }
                presentSourceChoice()
            } catch {
                guard sessionMatches(expectedSessionID, documentID: discarded.id) else { return }
                presentDeletionFailure(
                    error,
                    retry: { [weak self] in self?.confirmDiscardAndChooseAnother() })
            }
        }
    }

    func close(preserveSession: Bool = false) {
        importTask?.cancel()
        importTask = nil
        cancelPendingPersistence()
        beginNewSession()
        isPresented = false
        stage = .idle
        showingDiscardConfirmation = false
        showingReplaceConfirmation = false
        proofNotice = nil
        retryAction = nil
        password = nil
        if !preserveSession { clearTransientState() }
    }

    func acknowledgeFinishedDocument() {
        finishedDocumentID = nil
    }

    // MARK: Input

    func importFile(_ externalURL: URL) {
        guard startFreshSession(filename: externalURL.lastPathComponent, remoteURL: nil) else { return }
        guard let document else { return }
        let expectedSessionID = sessionID
        let expectedDocumentID = document.id
        stage = .staging
        importTask?.cancel()
        importTask = Task { [weak self] in
            guard let self else { return }
            do {
                let staged = try await sourceStager.stageExternalFile(
                    externalURL,
                    documentID: document.id,
                    maximumBytes: PDFImportLimits.maximumFileSizeBytes)
                try Task.checkCancellation()
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                sourceURL = staged
                self.document?.localSourcePath = staged.path
                self.document?.updatedAt = Date()
                if let updated = self.document { try store?.upsertDocument(updated) }
                extractStagedSource(password: nil)
            } catch is CancellationError {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID) {
                    handleCancellation()
                }
            } catch {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID) {
                    fail(error, retry: { [weak self] in self?.replaceFailedImport {
                        self?.importFile(externalURL)
                    } })
                }
            }
        }
    }

    func importLink(_ remoteURL: URL) {
        // URL paths can themselves be signed bearer material. Keep provisional
        // UI/storage generic until a trusted response supplies a safe filename.
        guard startFreshSession(filename: "Linked PDF.pdf", remoteURL: remoteURL) else { return }
        guard let document else { return }
        let expectedSessionID = sessionID
        let expectedDocumentID = document.id
        stage = .downloading(PDFDownloadProgress(receivedBytes: 0, expectedBytes: nil))
        importTask?.cancel()
        importTask = Task { [weak self] in
            guard let self else { return }
            do {
                let downloaded = try await downloadService.download(from: remoteURL) { progress in
                    await self.receiveDownloadProgress(
                        progress,
                        sessionID: expectedSessionID,
                        documentID: expectedDocumentID)
                }
                // The downloader transfers temp-file ownership on return. This
                // covers cancellation/session replacement before the stager has
                // a chance to adopt it; a successful move leaves nothing here.
                defer {
                    if FileManager.default.fileExists(atPath: downloaded.temporaryFileURL.path) {
                        try? FileManager.default.removeItem(at: downloaded.temporaryFileURL)
                    }
                }
                try Task.checkCancellation()
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                let staged = try await sourceStager.adoptDownloadedFile(
                    downloaded.temporaryFileURL,
                    documentID: document.id)
                // Once `source.pdf` is atomically published, retain it even if
                // this callback was superseded. The provisional row can recover
                // a complete source; deleting only its directory would strand it.
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                sourceURL = staged
                self.document?.sourceFilename = downloaded.suggestedFilename
                self.document?.sourceURL = downloaded.finalURL.absoluteString
                self.document?.localSourcePath = staged.path
                self.document?.updatedAt = Date()
                if let updated = self.document { try store?.upsertDocument(updated) }
                extractStagedSource(password: nil)
            } catch is CancellationError {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID) {
                    handleCancellation()
                }
            } catch {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID) {
                    fail(error, retry: { [weak self] in self?.replaceFailedImport {
                        self?.importLink(remoteURL)
                    } })
                }
            }
        }
    }

    func submitPassword(_ candidate: String) {
        // PDF passwords are opaque bytes represented as text. Leading/trailing
        // whitespace can be intentional and must never be normalized.
        let value = candidate
        guard !value.isEmpty else { return }

        if let document,
           isRevisingReadyDocument
            || document.importState == .proofing
            || document.importState == .sectioning {
            guard sourceUnlocks(with: value) else {
                stage = .passwordRequired("That password didn’t unlock the PDF. Try again.")
                return
            }
            password = value
            if !isRevisingReadyDocument {
                let savedPlans = loadSectionPlans(for: document)
                if document.importState == .sectioning {
                    if savedPlans.isEmpty {
                        prepareSections()
                    } else {
                        sectionPlans = savedPlans
                        stage = .sectionReview
                    }
                } else {
                    // A user may have returned from Sections to Proof before the
                    // app closed. Keep that validated draft warm without forcing
                    // them back into Section Review after entering a password.
                    sectionPlans = savedPlans
                    stage = .proof
                }
            } else {
                stage = .proof
            }
            return
        }

        password = value
        extractStagedSource(password: value)
    }

    func retry() { retryAction?() }

    func dismissProofNotice() {
        proofNotice = nil
    }

    private func presentProofNotice(title: String, message: String) {
        proofNotice = PDFProofNotice(title: title, message: message)
    }

    private func reportProofSaveFailure(_ error: Error) {
        presentProofNotice(
            title: "This Proof edit wasn’t saved",
            message: "Skim kept the last durable version. \(error.localizedDescription)")
    }

    private func replaceFailedImport(_ restart: @escaping @MainActor () -> Void) {
        importTask?.cancel()
        importTask = nil
        guard let superseded = document else {
            restart()
            return
        }
        beginNewSession()
        let expectedSessionID = sessionID
        stage = .deleting
        Task { [weak self] in
            guard let self else { return }
            do {
                try await deleteDocumentAndOwnedFiles(superseded)
                guard sessionMatches(expectedSessionID, documentID: superseded.id) else { return }
                restart()
            } catch {
                guard sessionMatches(expectedSessionID, documentID: superseded.id) else { return }
                presentDeletionFailure(
                    error,
                    retry: { [weak self] in self?.replaceFailedImport(restart) })
            }
        }
    }

    func cancelCurrentWork() {
        // Ask first. If the reader chooses “Continue importing”, the task has
        // never been cancelled and can keep making progress underneath the
        // confirmation dialog.
        showingDiscardConfirmation = true
    }

    @discardableResult
    private func startFreshSession(filename: String, remoteURL: URL?) -> Bool {
        importTask?.cancel()
        beginNewSession()
        clearTransientState()
        isPresented = true
        guard persistentStorageAvailable else {
            fail(
                title: "PDF storage is unavailable",
                message: "Skim could not open the private library required to retain and proof a PDF.",
                recovery: "Free some device storage and relaunch Skim, then try again.",
                canRetry: false)
            return false
        }
        if let recoverable = try? store?.recoverableDocuments().first {
            document = recoverable
            lastGoodState = recoverable.importState
            sourceURL = canonicalSourceURL(for: recoverable)
            stage = .recovery(recoverable)
            return false
        }
        let now = Date()
        let cleanFilename = filename.isEmpty ? "Imported PDF.pdf" : filename
        let provisional = ImportedDocument(
            title: URL(fileURLWithPath: cleanFilename).deletingPathExtension().lastPathComponent,
            sourceFilename: cleanFilename,
            sourceURL: remoteURL.map(PDFDownloadService.redactedForStorage)?.absoluteString,
            pageCount: 0,
            createdAt: now,
            updatedAt: now)
        document = provisional
        lastGoodState = .provisional
        do {
            try store?.upsertDocument(provisional)
            return true
        } catch {
            document = nil
            fail(error)
            return false
        }
    }

    // MARK: Extraction

    private func extractStagedSource(password: String?) {
        guard let sourceURL, var currentDocument = document else { return }
        let expectedSessionID = sessionID
        let expectedDocumentID = currentDocument.id
        stage = .extracting(PDFImportProgress(stage: .inspecting, completedPages: checkpointPages.count, totalPages: max(0, currentDocument.pageCount)))
        currentDocument.importState = .extracting
        lastGoodState = .extracting
        currentDocument.updatedAt = Date()
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.upsertDocument(currentDocument)
            document = currentDocument
        } catch {
            fail(error, retry: { [weak self] in self?.extractStagedSource(password: password) })
            return
        }

        let priorPages = checkpointPages
        importTask?.cancel()
        importTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await extractionService.extract(
                    from: sourceURL,
                    password: password,
                    priorPages: priorPages,
                    expectedSourceSHA256: priorPages.isEmpty
                        ? nil
                        : currentDocument.sourceFileHash,
                    progress: { progress in
                        await self.receiveExtractionProgress(
                            progress,
                            sessionID: expectedSessionID,
                            documentID: expectedDocumentID)
                    },
                    checkpoint: { checkpoint in
                        try await self.persist(
                            checkpoint: checkpoint,
                            sessionID: expectedSessionID,
                            documentID: expectedDocumentID)
                    })
                try Task.checkCancellation()
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                await finishExtraction(
                    result,
                    sessionID: expectedSessionID,
                    documentID: expectedDocumentID)
            } catch let error as PDFImportError where error == .locked || error == .incorrectPassword {
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                let prompt = error == .incorrectPassword
                    ? "That password didn’t unlock the PDF. Try again."
                    : "This PDF is protected. Enter its password to continue locally."
                stage = .passwordRequired(prompt)
            } catch is CancellationError {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID) {
                    handleCancellation()
                }
            } catch {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID) {
                    fail(error, retry: { [weak self] in
                        self?.extractStagedSource(password: self?.password)
                    })
                }
            }
        }
    }

    private func receiveDownloadProgress(
        _ progress: PDFDownloadProgress,
        sessionID: UUID,
        documentID: String
    ) {
        guard isPresented, sessionMatches(sessionID, documentID: documentID) else { return }
        stage = .downloading(progress)
    }

    private func receiveExtractionProgress(
        _ progress: PDFImportProgress,
        sessionID: UUID,
        documentID: String
    ) {
        guard isPresented, sessionMatches(sessionID, documentID: documentID) else { return }
        stage = .extracting(progress)
    }

    private func persist(
        checkpoint: PDFImportCheckpoint,
        sessionID: UUID,
        documentID: String
    ) async throws {
        guard sessionMatches(sessionID, documentID: documentID),
              var currentDocument = document,
              let store else { throw CancellationError() }
        var nextCheckpointPages = checkpointPages
        if let existing = nextCheckpointPages.firstIndex(where: {
            $0.pageIndex == checkpoint.completedPage.pageIndex
        }) {
            nextCheckpointPages[existing] = checkpoint.completedPage
        } else {
            nextCheckpointPages.append(checkpoint.completedPage)
            nextCheckpointPages.sort { $0.pageIndex < $1.pageIndex }
        }

        // One protected file per completed page keeps checkpoint work O(n).
        // Rewriting a growing JSON array for every page becomes O(n²) on long
        // books and can visibly stall the main actor.
        try await sourceStager.writeCheckpointPage(
            checkpoint,
            documentID: documentID)
        guard sessionMatches(sessionID, documentID: documentID) else {
            throw CancellationError()
        }

        currentDocument.checkpointPage = checkpoint.completedPage.pageIndex
        currentDocument.pageCount = checkpoint.totalPages
        currentDocument.sourceFileHash = checkpoint.sourceSHA256
        currentDocument.importState = .extracting
        currentDocument.updatedAt = Date()
        let pageBlocks = mapBlocks(
            pages: [checkpoint.completedPage],
            documentID: currentDocument.id,
            preservePageOrdinals: true)
        try store.saveImportCheckpoint(currentDocument, pageBlocks: pageBlocks)

        // Publish the new checkpoint to observers only after the one SQLite
        // transaction has committed its row and canonical page blocks.
        checkpointPages = nextCheckpointPages
        document = currentDocument
    }

    private func finishExtraction(
        _ result: PDFImportResult,
        sessionID expectedSessionID: UUID,
        documentID expectedDocumentID: String
    ) async {
        guard sessionMatches(expectedSessionID, documentID: expectedDocumentID),
              var currentDocument = document,
              let sourceURL else { return }

        // A hash stored in SQLite is only a claim. Before discarding the newly
        // retained source, verify that a ready duplicate still owns the exact
        // bytes its canonical blocks and geometry were produced from.
        let duplicateCandidates = ((try? store?.readyDocuments()) ?? []).filter {
            $0.id != currentDocument.id && $0.sourceFileHash == result.metadata.sha256
        }
        for duplicate in duplicateCandidates {
            guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
            guard duplicate.sourceAvailability == .retained else { continue }
            guard let duplicateSource = canonicalSourceURL(for: duplicate) else {
                persistMissingSource(
                    duplicate,
                    message: "The retained PDF is missing from Skim’s private library.")
                continue
            }
            let identity = await Self.verifyRetainedSource(
                at: duplicateSource,
                expectedSHA256: duplicate.sourceFileHash,
                permitsMissingHash: false)
            guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
            guard identity == .verified else {
                persistMissingSource(
                    duplicate,
                    message: identity == .mismatch
                        ? "The retained PDF was replaced by a different file."
                        : "The retained PDF could not be verified.")
                continue
            }

            do {
                try await deleteDocumentAndOwnedFiles(currentDocument)
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                finishedDocumentID = duplicate.id
                close()
            } catch {
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID) else { return }
                fail(
                    error,
                    retry: { [weak self] in
                        guard let self else { return }
                        Task {
                            await self.finishExtraction(
                                result,
                                sessionID: expectedSessionID,
                                documentID: expectedDocumentID)
                        }
                    })
            }
            return
        }

        checkpointPages = result.pages
        let now = Date()
        let metadataTitle = result.metadata.title?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        currentDocument.title = metadataTitle?.isEmpty == false
            ? metadataTitle!
            : bestTitle(from: result, fallback: currentDocument.title)
        currentDocument.author = result.metadata.author
        // The staged file is intentionally named `source.pdf`; retain the human
        // filename captured from Files or Content-Disposition instead.
        if currentDocument.sourceFilename.isEmpty {
            currentDocument.sourceFilename = result.metadata.fileName
        }
        currentDocument.localSourcePath = sourceURL.path
        currentDocument.sourceFileHash = result.metadata.sha256
        currentDocument.pageCount = result.metadata.pageCount
        currentDocument.checkpointPage = max(-1, result.metadata.pageCount - 1)
        currentDocument.warnings = result.warnings.map(\.message)
        currentDocument.importState = .proofing
        currentDocument.failureMessage = nil
        currentDocument.updatedAt = now

        let mapped = mapBlocks(
            pages: result.pages,
            documentID: currentDocument.id,
            preservePageOrdinals: false)
        let automaticFlags = makeAutomaticFlags(for: mapped)
        do {
            try writeExtractionResult(result, for: currentDocument)
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.saveExtractedProof(
                currentDocument,
                blocks: mapped,
                flags: automaticFlags)
        } catch {
            fail(error, retry: { [weak self] in
                guard let self, let retryDocumentID = self.document?.id else { return }
                let retrySessionID = self.sessionID
                self.importTask = Task { [weak self] in
                    await self?.finishExtraction(
                        result,
                        sessionID: retrySessionID,
                        documentID: retryDocumentID)
                }
            })
            return
        }

        document = currentDocument
        lastGoodState = .proofing
        blocks = mapped
        flags = automaticFlags
        outline = result.metadata.outlineEntries.compactMap { entry in
            entry.pageIndex.map { PDFSectionHint(title: entry.title, pageIndex: $0, level: entry.level) }
        }
        pageCount = result.metadata.pageCount
        stage = .proof
    }

    private func mapBlocks(
        pages: [PDFPageExtraction],
        documentID: String,
        preservePageOrdinals: Bool
    ) -> [DocumentBlock] {
        let now = Date()
        var globalOrdinal = 0
        var output: [DocumentBlock] = []
        for page in pages.sorted(by: { $0.pageIndex < $1.pageIndex }) {
            if page.orderedBlocks.isEmpty {
                let ordinal = preservePageOrdinals ? page.pageIndex * 10_000 : globalOrdinal
                globalOrdinal += 1
                let notice = "[Page \(page.pageIndex + 1): no readable text was found. Compare the original, then replace or exclude this block.]"
                output.append(DocumentBlock(
                    id: UUID().uuidString,
                    documentId: documentID,
                    kind: .placeholder,
                    extractedText: notice,
                    readingText: notice,
                    originalOrdinal: ordinal,
                    ordinal: ordinal,
                    pageStart: page.pageIndex,
                    extractionConfidence: 0,
                    reviewStatus: .needsReview,
                    sourceRegions: [SourceRegion(
                        pageIndex: page.pageIndex,
                        rects: [NormalizedRect(x: 0, y: 0, width: 1, height: 1)],
                        extractionMethod: page.extractionMethod,
                        granularity: .page,
                        confidence: 0,
                        readingRange: UTF16TextRange(
                            location: 0,
                            length: (notice as NSString).length))],
                    createdAt: now,
                    updatedAt: now))
                continue
            }
            for (pageOrdinal, extracted) in page.orderedBlocks.enumerated() {
                let ordinal = preservePageOrdinals
                    ? page.pageIndex * 10_000 + pageOrdinal
                    : globalOrdinal
                globalOrdinal += 1
                let alignments = validAlignments(extracted.wordOrigins, in: extracted.readingText)
                let wordCoverage = extracted.wordOrigins.isEmpty
                    ? 0
                    : Double(alignments.count) / Double(extracted.wordOrigins.count)
                let wordReliable = wordCoverage >= 0.8 && extracted.confidence >= 0.72
                let sourceRegion = SourceRegion(
                    pageIndex: page.pageIndex,
                    rects: [extracted.normalizedBounds],
                    extractionMethod: extracted.extractionMethod,
                    granularity: wordReliable ? .word : .block,
                    confidence: extracted.confidence,
                    sourceText: extracted.rawText,
                    readingRange: UTF16TextRange(
                        location: 0,
                        length: (extracted.readingText as NSString).length),
                    wordAlignments: wordReliable ? alignments : [])
                let reviewWarnings: Set<PDFPageWarning> = [
                    .sparseEmbeddedText,
                    .garbledEmbeddedText,
                    .lowConfidenceOCR,
                    .ocrUnavailable,
                    .noReadableText,
                    .uncertainReadingOrder,
                    .complexLayout,
                ]
                // Wordless debris starts out of the reading path, so it never
                // asks for review; Proof still shows it for recovery.
                let needsReview = !extracted.isWordlessFragment
                    && (extracted.confidence < 0.78
                        || !reviewWarnings.isDisjoint(with: page.warnings)
                        || extracted.kind == .placeholder
                        || extracted.kind == .table
                        || extracted.kind == .equation
                        || extracted.kind == .figure)
                output.append(DocumentBlock(
                    id: UUID().uuidString,
                    documentId: documentID,
                    kind: extracted.kind,
                    // `extractedText` is the reset target shown in Proof. Keep
                    // it in the same cleaned coordinate space as word origins;
                    // the untouched PDF string remains in SourceRegion.sourceText.
                    extractedText: extracted.readingText,
                    readingText: extracted.readingText,
                    originalOrdinal: ordinal,
                    ordinal: ordinal,
                    headingLevel: extracted.kind == .heading ? 1 : nil,
                    pageStart: page.pageIndex,
                    extractionConfidence: extracted.confidence,
                    isExcluded: extracted.probableRunningMatter != nil
                        || extracted.isWordlessFragment,
                    reviewStatus: needsReview ? .needsReview : .unreviewed,
                    sourceRegions: [sourceRegion],
                    createdAt: now,
                    updatedAt: now))
            }
        }
        return output
    }

    private func validAlignments(
        _ origins: [PDFWordOrigin],
        in readingText: String
    ) -> [SourceWordAlignment] {
        let nsText = readingText as NSString
        return origins.compactMap { origin in
            let range = NSRange(
                location: origin.readingRange.location,
                length: origin.readingRange.length)
            guard range.location >= 0,
                  range.length > 0,
                  NSMaxRange(range) <= nsText.length else { return nil }
            let mapped = nsText.substring(with: range)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: .punctuationCharacters)
            let source = origin.text
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: .punctuationCharacters)
            guard mapped == source else { return nil }
            return SourceWordAlignment(
                readingRange: origin.readingRange,
                rect: origin.normalizedBounds,
                confidence: origin.confidence)
        }
    }

    private func makeAutomaticFlags(for blocks: [DocumentBlock]) -> [DocumentFlag] {
        let now = Date()
        return blocks.compactMap { block in
            guard block.reviewStatus == .needsReview else { return nil }
            let kind: DocumentFlagKind
            if block.kind == .table || block.kind == .equation
                || block.kind == .figure || block.kind == .placeholder {
                kind = .complexLayout
            } else if block.sourceRegions.first?.extractionMethod == .visionOCR {
                kind = .lowConfidenceOCR
            } else {
                kind = .readingOrder
            }
            return DocumentFlag(
                documentId: block.documentId,
                blockId: block.id,
                kind: kind,
                note: "Skim marked this spot for a quick source check.",
                sourceRegion: block.sourceRegions.first,
                createdAt: now,
                updatedAt: now)
        }
    }

    // MARK: Proof editing

    func updateBlock(_ block: DocumentBlock) {
        guard let index = blocks.firstIndex(where: { $0.id == block.id }) else { return }
        let previous = blocks[index]
        var updated = block
        if updated.readingText != previous.readingText {
            // Once the proof text changes, the extractor's word offsets are no
            // longer an honest map. Keep the source region, but deliberately
            // fall back to block-level placement until a focused re-OCR creates
            // a new alignment.
            let restoredExtractorText = updated.readingText == updated.extractedText
            let hasMultipleRegions = updated.sourceRegions.count > 1
            updated.sourceRegions = updated.sourceRegions.map { region in
                var mapped = region
                let preciseAlignments = mapped.wordAlignments
                let savedBlockRange = mapped.originalReadingRange
                // Keep dormant word geometry so Reset can restore exact source
                // placement. A manual edit uses only the honest block envelope.
                mapped.granularity = restoredExtractorText && !preciseAlignments.isEmpty
                    ? .word : .block
                if restoredExtractorText, !preciseAlignments.isEmpty {
                    let lower = preciseAlignments.map(\.readingRange.location).min() ?? 0
                    let upper = preciseAlignments.map(\.readingRange.upperBound).max() ?? lower
                    mapped.readingRange = UTF16TextRange(
                        location: lower,
                        length: max(0, upper - lower))
                    mapped.wordAlignments = preciseAlignments
                    mapped.originalReadingRange = nil
                } else if restoredExtractorText, let savedBlockRange {
                    // Block-only source geometry has no word offsets from which
                    // Reset could reconstruct its original regional span. Keep
                    // that extractor-coordinate range explicitly and durably.
                    mapped.readingRange = savedBlockRange
                    mapped.originalReadingRange = nil
                } else if hasMultipleRegions {
                    // A free-form edit can change offsets across merged pages.
                    // Clearing the regional span makes Source Lens explicitly
                    // coarse instead of opening a confidently wrong page.
                    if mapped.originalReadingRange == nil {
                        mapped.originalReadingRange = mapped.readingRange
                    }
                    mapped.readingRange = nil
                } else {
                    // A single source envelope remains an honest coarse map for
                    // the whole corrected block, including newly appended text.
                    mapped.readingRange = UTF16TextRange(
                        location: 0,
                        length: (updated.readingText as NSString).length)
                }
                return mapped
            }
        }
        updated.updatedAt = Date()
        let changesProofMembership = updated.reviewStatus != previous.reviewStatus
            || updated.isExcluded != previous.isExcluded
            || updated.extractionConfidence != previous.extractionConfidence
        let wasReadable = !previous.readingText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        let isReadable = !updated.readingText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        let changesSectionPlanStructure = updated.isExcluded != previous.isExcluded
            || wasReadable != isReadable
        // Publish the edit immediately so the native text system never waits on
        // JSON encoding or SQLite. New imports coalesce durable writes while the
        // reader is typing; ready-document revisions stay as an isolated draft
        // until finalization atomically publishes the new reads and mappings.
        blocks[index] = updated
        if changesProofMembership { proofStructureRevision &+= 1 }
        if changesSectionPlanStructure, !sectionPlans.isEmpty {
            refreshSectionPlanMetadata()
        }
        guard !isRevisingReadyDocument else { return }
        queueProofBlockSave(updated)
    }

    /// Flushes coalesced Proof/Section edits before a lifecycle transition. The
    /// return value lets callers refuse to finalize or leave a resumable import
    /// when storage is unavailable instead of silently dropping the last words.
    @discardableResult
    func flushPendingEdits() -> Bool {
        let proofSaved = flushPendingProofBlockSaves()
        let sectionsSaved = flushPendingSectionPlans()
        return proofSaved && sectionsSaved
    }

    private func queueProofBlockSave(_ block: DocumentBlock) {
        pendingProofBlockSaves[block.id] = block
        proofBlockSaveTasks[block.id]?.cancel()
        let expectedSessionID = sessionID
        let expectedDocumentID = block.documentId
        proofBlockSaveTasks[block.id] = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(280))
            } catch {
                return
            }
            guard let self,
                  self.sessionMatches(expectedSessionID, documentID: expectedDocumentID)
            else { return }
            _ = self.persistPendingProofBlock(id: block.id)
        }
    }

    @discardableResult
    private func persistPendingProofBlock(id: String) -> Bool {
        proofBlockSaveTasks[id]?.cancel()
        proofBlockSaveTasks[id] = nil
        guard let pending = pendingProofBlockSaves[id] else { return true }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.upsertBlock(pending)
            // A newer edit cannot arrive while this synchronous main-actor write
            // is running, but compare identities defensively if that ever moves.
            if pendingProofBlockSaves[id]?.updatedAt == pending.updatedAt {
                pendingProofBlockSaves[id] = nil
            }
            return true
        } catch {
            reportProofSaveFailure(error)
            return false
        }
    }

    private func flushPendingProofBlockSaves() -> Bool {
        let ids = Array(pendingProofBlockSaves.keys)
        proofBlockSaveTasks.values.forEach { $0.cancel() }
        proofBlockSaveTasks.removeAll()
        var succeeded = true
        for id in ids where !persistPendingProofBlock(id: id) {
            succeeded = false
        }
        return succeeded
    }

    private func cancelPendingProofBlockSaves() {
        proofBlockSaveTasks.values.forEach { $0.cancel() }
        proofBlockSaveTasks.removeAll()
        pendingProofBlockSaves.removeAll()
    }

    func moveBlock(_ block: DocumentBlock, by delta: Int) {
        guard flushPendingProofBlockSaves() else { return }
        guard let index = blocks.firstIndex(where: { $0.id == block.id }) else { return }
        let destination = index + delta
        guard blocks.indices.contains(destination) else { return }
        let crossedBlockID = blocks[destination].id
        var reordered = blocks
        if isRevisingReadyDocument,
           reordered[index].sectionId != reordered[destination].sectionId,
           let destinationSectionID = reordered[destination].sectionId {
            // Crossing an approved boundary is an explicit reassignment, not a
            // cosmetic reorder that Section Review may silently undo.
            reordered[index].sectionId = destinationSectionID
        }
        reordered.swapAt(index, destination)
        normalizeBlockOrdinals(&reordered)
        let now = Date()
        reordered[index].updatedAt = now
        reordered[destination].updatedAt = now
        if isRevisingReadyDocument {
            blocks = reordered
            reconcileSectionPlansAfterMove(
                movedBlockID: block.id,
                crossedBlockID: crossedBlockID)
            proofStructureRevision &+= 1
            return
        }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.upsertBlocks([
                reordered[index],
                reordered[destination],
            ])
            blocks = reordered
            reconcileSectionPlansAfterMove(
                movedBlockID: block.id,
                crossedBlockID: crossedBlockID)
            proofStructureRevision &+= 1
        } catch {
            reportProofSaveFailure(error)
        }
    }

    func mergeBlockWithNext(_ block: DocumentBlock) {
        guard flushPendingProofBlockSaves() else { return }
        guard let index = blocks.firstIndex(where: { $0.id == block.id }),
              blocks.indices.contains(index + 1) else { return }
        let originalFirst = blocks[index]
        let second = blocks[index + 1]
        guard originalFirst.readingText == originalFirst.extractedText,
              second.readingText == second.extractedText else {
            presentProofNotice(
                title: "Reset before merging",
                message: "Reset both corrected blocks before merging so their extractor baselines and source positions stay recoverable.")
            return
        }
        if isRevisingReadyDocument,
           originalFirst.sectionId != second.sectionId {
            presentProofNotice(
                title: "Merge these sections instead",
                message: "These blocks belong to different approved reads. Continue to Sections and merge the sections there so Skim can carry both reading histories forward safely.")
            return
        }
        let separator = originalFirst.readingText.isEmpty || second.readingText.isEmpty ? "" : "\n\n"
        let mergedReadingText = [originalFirst.readingText, second.readingText]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        let mergedExtractedText = [originalFirst.extractedText, second.extractedText]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        let secondOffset = (originalFirst.readingText as NSString).length
            + (separator as NSString).length
        let now = Date()
        var first = DocumentBlock(
            id: originalFirst.id,
            documentId: originalFirst.documentId,
            kind: originalFirst.kind,
            extractedText: mergedExtractedText,
            readingText: mergedReadingText,
            originalOrdinal: min(originalFirst.originalOrdinal, second.originalOrdinal),
            ordinal: originalFirst.ordinal,
            headingLevel: originalFirst.headingLevel,
            pageStart: min(originalFirst.pageStart, second.pageStart),
            pageEnd: max(originalFirst.pageEnd, second.pageEnd),
            extractionConfidence: min(originalFirst.extractionConfidence, second.extractionConfidence),
            isExcluded: originalFirst.isExcluded && second.isExcluded,
            reviewStatus: .reviewed,
            sourceRegions: mergedSourceRegions(
                first: originalFirst.sourceRegions,
                second: second.sourceRegions,
                secondUTF16Offset: secondOffset),
            createdAt: originalFirst.createdAt,
            updatedAt: now)
        first.sectionId = originalFirst.sectionId
        if originalFirst.sectionId == second.sectionId,
           let firstRange = originalFirst.canonicalRange,
           let secondRange = second.canonicalRange {
            let lower = min(firstRange.location, secondRange.location)
            let upper = max(firstRange.upperBound, secondRange.upperBound)
            first.canonicalRange = UTF16TextRange(location: lower, length: upper - lower)
        } else {
            first.canonicalRange = nil
        }
        var reordered = blocks
        reordered[index] = first
        reordered.remove(at: index + 1)
        var retargetedFlags = flags
        for flagIndex in retargetedFlags.indices where retargetedFlags[flagIndex].blockId == second.id {
            retargetedFlags[flagIndex].blockId = first.id
            retargetedFlags[flagIndex].updatedAt = now
        }
        normalizeBlockOrdinals(&reordered)
        if isRevisingReadyDocument {
            blocks = reordered
            flags = retargetedFlags
            reconcileSectionPlansAfterMerge(
                keptBlockID: first.id,
                removedBlockID: second.id)
            proofStructureRevision &+= 1
            return
        }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.mergeBlocks(
                keeping: first,
                removingBlockID: second.id,
                removedOrdinal: second.ordinal)
            blocks = reordered
            flags = retargetedFlags
            reconcileSectionPlansAfterMerge(
                keptBlockID: first.id,
                removedBlockID: second.id)
            proofStructureRevision &+= 1
        } catch {
            reportProofSaveFailure(error)
        }
    }

    func splitBlock(_ block: DocumentBlock) {
        guard flushPendingProofBlockSaves() else { return }
        guard let index = blocks.firstIndex(where: { $0.id == block.id }) else { return }
        guard block.readingText == block.extractedText else {
            presentProofNotice(
                title: "Reset before splitting",
                message: "This correction still has one extractor baseline. Reset it, split the source block, then edit either half so Skim never invents an OCR original.")
            return
        }
        let text = block.readingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let split = bestTextSplit(in: text) else { return }
        let firstText = String(text[..<split]).trimmingCharacters(in: .whitespacesAndNewlines)
        let secondText = String(text[split...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !firstText.isEmpty, !secondText.isEmpty else { return }

        let now = Date()
        let trimmedNSString = text as NSString
        let fullNSString = block.readingText as NSString
        let trimmedRange = fullNSString.range(of: text)
        guard trimmedRange.location != NSNotFound else { return }
        let firstTrimmedRange = trimmedNSString.range(of: firstText)
        let remainingLocation = min(trimmedNSString.length, NSMaxRange(firstTrimmedRange))
        let secondTrimmedRange = trimmedNSString.range(
            of: secondText,
            options: [],
            range: NSRange(location: remainingLocation, length: trimmedNSString.length - remainingLocation))
        let firstRange = NSRange(
            location: trimmedRange.location + firstTrimmedRange.location,
            length: firstTrimmedRange.length)
        let secondRange = NSRange(
            location: trimmedRange.location + secondTrimmedRange.location,
            length: secondTrimmedRange.length)
        var first = DocumentBlock(
            id: block.id,
            documentId: block.documentId,
            kind: block.kind,
            extractedText: firstText,
            readingText: firstText,
            originalOrdinal: block.originalOrdinal,
            ordinal: block.ordinal,
            headingLevel: block.headingLevel,
            pageStart: block.pageStart,
            pageEnd: block.pageEnd,
            extractionConfidence: block.extractionConfidence,
            isExcluded: block.isExcluded,
            reviewStatus: .reviewed,
            sourceRegions: sourceRegions(block.sourceRegions, within: firstRange),
            createdAt: block.createdAt,
            updatedAt: now)
        first.sectionId = block.sectionId
        first.canonicalRange = shiftedCanonicalRange(block.canonicalRange, by: firstRange)
        var second = DocumentBlock(
            documentId: block.documentId,
            kind: block.kind,
            extractedText: secondText,
            readingText: secondText,
            originalOrdinal: block.originalOrdinal,
            ordinal: block.ordinal + 1,
            headingLevel: block.headingLevel,
            pageStart: block.pageStart,
            pageEnd: block.pageEnd,
            extractionConfidence: block.extractionConfidence,
            isExcluded: block.isExcluded,
            reviewStatus: .reviewed,
            sourceRegions: sourceRegions(block.sourceRegions, within: secondRange),
            createdAt: now,
            updatedAt: now)
        second.sectionId = block.sectionId
        second.canonicalRange = shiftedCanonicalRange(block.canonicalRange, by: secondRange)
        var reordered = blocks
        reordered[index] = first
        reordered.insert(second, at: index + 1)
        normalizeBlockOrdinals(&reordered)
        if isRevisingReadyDocument {
            blocks = reordered
            reconcileSectionPlansAfterSplit(
                originalBlockID: first.id,
                insertedBlockID: second.id)
            proofStructureRevision &+= 1
            return
        }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.splitBlock(keeping: first, inserting: second)
            blocks = reordered
            reconcileSectionPlansAfterSplit(
                originalBlockID: first.id,
                insertedBlockID: second.id)
            proofStructureRevision &+= 1
        } catch {
            reportProofSaveFailure(error)
        }
    }

    func flagBlock(_ block: DocumentBlock, kind: DocumentFlagKind) {
        guard !flags.contains(where: {
            $0.blockId == block.id && $0.kind == kind && $0.status == .unresolved
        }) else { return }
        let now = Date()
        let flag = DocumentFlag(
            documentId: block.documentId,
            blockId: block.id,
            kind: kind,
            sourceRegion: block.sourceRegions.first,
            createdAt: now,
            updatedAt: now)
        if isRevisingReadyDocument {
            flags.append(flag)
            return
        }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.upsertFlag(flag)
            flags.append(flag)
        } catch {
            reportProofSaveFailure(error)
        }
    }

    func resolveFlags(for block: DocumentBlock) {
        guard flushPendingProofBlockSaves() else { return }
        let now = Date()
        guard let blockIndex = blocks.firstIndex(where: { $0.id == block.id }) else { return }
        var reviewed = blocks[blockIndex]
        reviewed.reviewStatus = .reviewed
        reviewed.updatedAt = now
        if isRevisingReadyDocument {
            for index in flags.indices
            where flags[index].blockId == block.id && flags[index].status == .unresolved {
                flags[index].status = .resolved
                flags[index].updatedAt = now
            }
            blocks[blockIndex] = reviewed
            proofStructureRevision &+= 1
            return
        }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.resolveFlagsAndReviewBlock(reviewed, updatedAt: now)
            for index in flags.indices
            where flags[index].blockId == block.id && flags[index].status == .unresolved {
                flags[index].status = .resolved
                flags[index].updatedAt = now
            }
            blocks[blockIndex] = reviewed
            proofStructureRevision &+= 1
        } catch {
            reportProofSaveFailure(error)
        }
    }

    func reOCR(_ block: DocumentBlock) {
        // A merged block may span pages/regions. Replacing all of it with OCR
        // from only the first crop would silently discard the remaining source.
        guard flushPendingProofBlockSaves() else { return }
        guard block.readingText == block.extractedText else {
            presentProofNotice(
                title: "Reset before re-scanning",
                message: "Reset this correction before re-scanning so Skim never replaces text you wrote without an explicit choice.")
            return
        }
        guard block.sourceRegions.count == 1,
              let sourceURL,
              let region = block.sourceRegions.first,
              let bounds = union(region.rects) else { return }
        let expectedSessionID = sessionID
        let expectedDocumentID = block.documentId
        let expectedProofWorkID = UUID()
        proofTask?.cancel()
        proofWorkID = expectedProofWorkID
        isProofWorking = true
        proofTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID),
                   proofWorkID == expectedProofWorkID {
                    isProofWorking = false
                    proofWorkID = nil
                    proofTask = nil
                }
            }
            do {
                let replacement = try await extractionService.recognizeRegion(
                    in: sourceURL,
                    pageIndex: region.pageIndex,
                    normalizedBounds: bounds,
                    password: password)
                guard sessionMatches(expectedSessionID, documentID: expectedDocumentID),
                      proofWorkID == expectedProofWorkID,
                      !Task.isCancelled else { return }
                let alignments = validAlignments(
                    replacement.wordOrigins,
                    in: replacement.readingText)
                let updated = DocumentBlock(
                    id: block.id,
                    documentId: block.documentId,
                    kind: block.kind,
                    // A successful focused scan becomes the new honest reset
                    // baseline together with its matching word geometry.
                    extractedText: replacement.readingText,
                    readingText: replacement.readingText,
                    originalOrdinal: block.originalOrdinal,
                    ordinal: block.ordinal,
                    headingLevel: block.headingLevel,
                    pageStart: block.pageStart,
                    pageEnd: block.pageEnd,
                    extractionConfidence: replacement.confidence,
                    isExcluded: block.isExcluded,
                    reviewStatus: .reviewed,
                    sourceRegions: [SourceRegion(
                        pageIndex: replacement.pageIndex,
                        rects: [replacement.normalizedBounds],
                        extractionMethod: .visionOCR,
                        granularity: alignments.isEmpty ? .block : .word,
                        confidence: replacement.confidence,
                        sourceText: replacement.rawText,
                        readingRange: UTF16TextRange(
                            location: 0,
                            length: (replacement.readingText as NSString).length),
                        wordAlignments: alignments)],
                    createdAt: block.createdAt,
                    updatedAt: Date())
                guard let index = blocks.firstIndex(where: { $0.id == updated.id }),
                      blocks[index].updatedAt == block.updatedAt else { return }
                if !isRevisingReadyDocument {
                    do {
                        guard let store else {
                            throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
                        }
                        try store.upsertBlock(updated)
                    } catch {
                        reportProofSaveFailure(error)
                        return
                    }
                }
                guard let committedIndex = blocks.firstIndex(where: { $0.id == updated.id }),
                      blocks[committedIndex].updatedAt == block.updatedAt else { return }
                blocks[committedIndex] = updated
                proofStructureRevision &+= 1
            } catch PDFImportError.cancelled {
                return
            } catch is CancellationError {
                return
            } catch {
                if sessionMatches(expectedSessionID, documentID: expectedDocumentID),
                   proofWorkID == expectedProofWorkID,
                   !Task.isCancelled {
                    flagBlock(block, kind: .lowConfidenceOCR)
                }
            }
        }
    }

    // MARK: Sectioning and finalization

    func prepareSections() {
        guard flushPendingEdits(), var document else { return }
        if !sectionPlans.isEmpty, sectionPlansAreCurrent(sectionPlans) {
            refreshSectionPlanMetadata()
            stage = .sectionReview
            _ = persistSectionPlansNow()
            return
        }
        if isRevisingReadyDocument {
            do {
                guard let store else {
                    throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
                }
                let existing = try store.sections(documentId: document.id)
                guard !existing.isEmpty else {
                    throw PDFImportError.fileAccess("The approved section map is missing.")
                }
                stage = .sectionReview
                sectionPlans = reconciledSectionPlans(existing)
                _ = persistSectionPlansNow()
            } catch {
                reportProofSaveFailure(error)
            }
            return
        }
        let toc = inferTableOfContentsHints(from: blocks)
        let drafts = PDFSectioner.makeSections(
            documentTitle: document.title,
            blocks: blocks,
            outline: outline,
            tableOfContents: toc)
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.updateDocumentState(
                id: document.id,
                state: .sectioning,
                updatedAt: Date())
            document.importState = .sectioning
            document.updatedAt = Date()
            self.document = document
            lastGoodState = .sectioning
            stage = .sectionReview
            sectionPlans = drafts.map { PDFSectionPlan(draft: $0) }
            guard persistSectionPlansNow() else { return }
        } catch {
            reportProofSaveFailure(error)
        }
    }

    func returnToProof() {
        guard flushPendingEdits() else { return }
        if !isRevisingReadyDocument, let document {
            do {
                guard let store else {
                    throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
                }
                try store.updateDocumentState(id: document.id, state: .proofing, updatedAt: Date())
                var updated = document
                updated.importState = .proofing
                updated.updatedAt = Date()
                self.document = updated
                lastGoodState = .proofing
            } catch {
                reportProofSaveFailure(error)
                return
            }
        }
        stage = .proof
    }

    /// UI entry point for final approval. Immutable section assembly and
    /// tokenization run away from the main actor; publishing stays one atomic
    /// transaction on the store's owning actor.
    func beginFinalization() {
        guard flushPendingEdits(), let document else { return }
        let readableBlockIDs = Set(blocks.lazy.filter { block in
            !block.isExcluded
                && !block.readingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.map(\.id))
        guard sectionPlans.contains(where: { plan in
            plan.isIncluded && plan.blockIds.contains(where: readableBlockIDs.contains)
        }) else { return }
        stage = .finishing
        let expectedSessionID = sessionID
        let expectedDocumentID = document.id
        let currentDocument = document
        let included = sectionPlans.filter(\.isIncluded).sorted { $0.ordinal < $1.ordinal }
        let proofBlocks = blocks
        let now = Date()
        finalizationTask?.cancel()
        finalizationTask = Task { [weak self] in
            do {
                let prepared = try await Self.prepareFinalization(
                    plans: included,
                    blocks: proofBlocks,
                    documentID: expectedDocumentID,
                    at: now)
                try Task.checkCancellation()
                guard let self,
                      self.sessionMatches(expectedSessionID, documentID: expectedDocumentID),
                      self.stage == .finishing
                else { return }
                self.finalizationTask = nil
                self.publishFinalization(
                    prepared,
                    document: currentDocument,
                    proofBlocks: proofBlocks,
                    at: now)
            } catch is CancellationError {
                // A close, replacement, or newer session owns the UI now.
            } catch {
                guard let self,
                      self.sessionMatches(expectedSessionID, documentID: expectedDocumentID),
                      self.stage == .finishing
                else { return }
                self.finalizationTask = nil
                self.fail(error, retry: { [weak self] in self?.beginFinalization() })
            }
        }
    }

    func finalizeDocument() {
        guard flushPendingEdits() else { return }
        guard let currentDocument = document else { return }
        let included = sectionPlans.filter(\.isIncluded).sorted { $0.ordinal < $1.ordinal }
        guard !included.isEmpty else { return }
        stage = .finishing

        let now = Date()
        let prepared = Self.prepareFinalizationSynchronously(
            plans: included,
            blocks: blocks,
            documentID: currentDocument.id,
            at: now)
        publishFinalization(
            prepared,
            document: currentDocument,
            proofBlocks: blocks,
            at: now)
    }

    nonisolated private static func prepareFinalization(
        plans: [PDFSectionPlan],
        blocks: [DocumentBlock],
        documentID: String,
        at now: Date
    ) async throws -> [PreparedPDFSection] {
        var prepared: [PreparedPDFSection] = []
        prepared.reserveCapacity(plans.count)
        for (ordinal, plan) in plans.enumerated() {
            try Task.checkCancellation()
            if let value = prepareSection(
                plan: plan,
                ordinal: ordinal,
                blocks: blocks,
                documentID: documentID,
                at: now)
            {
                prepared.append(value)
            }
        }
        return prepared
    }

    nonisolated private static func prepareFinalizationSynchronously(
        plans: [PDFSectionPlan],
        blocks: [DocumentBlock],
        documentID: String,
        at now: Date
    ) -> [PreparedPDFSection] {
        plans.enumerated().compactMap { ordinal, plan in
            prepareSection(
                plan: plan,
                ordinal: ordinal,
                blocks: blocks,
                documentID: documentID,
                at: now)
        }
    }

    nonisolated private static func prepareSection(
        plan: PDFSectionPlan,
        ordinal: Int,
        blocks: [DocumentBlock],
        documentID: String,
        at now: Date
    ) -> PreparedPDFSection? {
        var section = plan.materialize(documentId: documentID, at: now)
        section.ordinal = ordinal
        let proposedTitle = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
        section.title = proposedTitle.isEmpty ? "Section \(ordinal + 1)" : proposedTitle
        let assembly = PDFSectionAssembler.assemble(section: section, blocks: blocks)
        let ledger = Ledger.tokenize(assembly.text)
        guard !ledger.readingTokens.isEmpty else { return nil }
        section.wordCount = ledger.readingTokens.count
        return PreparedPDFSection(
            plan: plan,
            section: section,
            assembly: assembly,
            ledger: ledger)
    }

    private func publishFinalization(
        _ prepared: [PreparedPDFSection],
        document currentDocument: ImportedDocument,
        proofBlocks: [DocumentBlock],
        at now: Date
    ) {
        var currentDocument = currentDocument
        guard !prepared.isEmpty else {
            fail(
                title: "Nothing to add",
                message: "Every proposed section is empty or excluded.",
                recovery: "Return to Proof and include at least one readable block.",
                canRetry: false)
            return
        }

        let revisionSeeds: [RevisionReadSeed?]
        do {
            revisionSeeds = isRevisingReadyDocument
                ? try makeRevisionReadSeeds(for: prepared, at: now)
                : Array(repeating: nil, count: prepared.count)
        } catch {
            fail(error, retry: { [weak self] in self?.beginFinalization() })
            return
        }

        var materialized: [DocumentSection] = []
        var reads: [ReadItem] = []
        var assembledBlocks: [DocumentBlock] = []
        let defaultWPM = UserDefaults.standard.object(forKey: "skim.defaultWpm") as? Int ?? 400

        for (index, value) in prepared.enumerated() {
            var section = value.section
            let seed = revisionSeeds[index]
            let legacyExisting = !isRevisingReadyDocument
                ? value.plan.readItemId.flatMap { id in (try? store?.readItem(id: id)) ?? nil }
                : nil
            let identity = seed?.identity ?? legacyExisting
            let style = seed?.progressStyle ?? identity
            let readID = identity?.id ?? UUID().uuidString
            section.readItemId = readID
            materialized.append(section)
            assembledBlocks.append(contentsOf: value.assembly.blocks)

            let status = seed?.status ?? identity?.status ?? .active
            let completedAt = status == .completed
                ? (seed?.completedAt ?? identity?.completedAt ?? now)
                : nil
            let lastCharOffset: Int
            let lastTokenIndex: Int
            if status == .completed {
                lastTokenIndex = max(0, value.ledger.readingTokens.count - 1)
                lastCharOffset = value.ledger.anchors.last
                    ?? max(0, (value.assembly.text as NSString).length - 1)
            } else {
                lastCharOffset = min(
                    max(0, seed?.charOffset ?? identity?.lastCharOffset ?? 0),
                    max(0, (value.assembly.text as NSString).length - 1))
                lastTokenIndex = PositionReconciler.tokenIndex(
                    nearestTo: lastCharOffset,
                    anchors: value.ledger.anchors)
            }

            reads.append(ReadItem(
                id: readID,
                title: section.title,
                body: value.assembly.text,
                source: .pdfDocument,
                sourcePath: currentDocument.localSourcePath,
                textHash: TextHash.of(value.assembly.text),
                wordCount: value.ledger.readingTokens.count,
                createdAt: identity?.createdAt ?? now,
                updatedAt: now,
                completedAt: completedAt,
                lastTokenIndex: lastTokenIndex,
                lastWpm: style?.lastWpm ?? defaultWPM,
                readingHand: style?.readingHand ?? "right",
                status: status,
                tokenizerVersion: Ledger.segmentationVersion,
                lastCharOffset: lastCharOffset,
                isPinned: seed?.isPinned ?? identity?.isPinned ?? false,
                documentId: currentDocument.id,
                sectionId: section.id,
                sectionOrdinal: section.ordinal))
        }

        currentDocument.importState = .ready
        currentDocument.approvedAt = now
        currentDocument.updatedAt = now
        let previousActiveSectionID = currentDocument.activeSectionId
        let previousActiveReadID = previousActiveSectionID.flatMap { id in
            ((try? store?.section(id: id)) ?? nil)?.readItemId
        }
        currentDocument.activeSectionId = previousActiveReadID.flatMap { activeReadID in
            materialized.first(where: { $0.readItemId == activeReadID })?.id
        } ?? (materialized.contains(where: { $0.id == previousActiveSectionID })
            ? previousActiveSectionID
            : materialized.first?.id)
        currentDocument.failureMessage = nil
        let assembledByID = Dictionary(uniqueKeysWithValues: assembledBlocks.map { ($0.id, $0) })
        let publishedProofBlocks = proofBlocks.map { block -> DocumentBlock in
            if let assembled = assembledByID[block.id] { return assembled }
            var unassigned = block
            unassigned.sectionId = nil
            unassigned.canonicalRange = nil
            return unassigned
        }
        let publishedBlockIDs = Set(publishedProofBlocks.map(\.id))
        let publishedFlags = flags.filter { flag in
            flag.blockId.map(publishedBlockIDs.contains) ?? true
        }
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            try store.finalizeDocument(
                currentDocument,
                sections: materialized,
                readItems: reads,
                assembledBlocks: assembledBlocks,
                proofBlocks: publishedProofBlocks,
                flags: publishedFlags)
            document = currentDocument
            lastGoodState = .ready
            finishedDocumentID = currentDocument.id
            removeCompletedImportArtifacts(for: currentDocument)
            close()
        } catch {
            fail(error, retry: { [weak self] in self?.beginFinalization() })
        }
    }

    private struct PreparedPDFSection: Sendable {
        var plan: PDFSectionPlan
        var section: DocumentSection
        var assembly: PDFSectionAssembly
        var ledger: LedgerResult
    }

    private struct PriorPDFReadProgress {
        var section: DocumentSection
        var read: ReadItem
        var orderByBlockID: [String: Int]
        var cursorBlockID: String?
        var cursorOffsetInBlock: Int
    }

    private struct RevisionReadSeed {
        var identity: ReadItem?
        var progressStyle: ReadItem?
        var status: ReadStatus
        var completedAt: Date?
        var charOffset: Int
        var isPinned: Bool
    }

    /// Re-project approved reading state through a newly split, merged, moved,
    /// or edited section plan. Progress follows the source block containing the
    /// durable UTF-16 cursor; a prefix split behind that cursor is completed,
    /// while a merge stops at the first unfinished source section.
    private func makeRevisionReadSeeds(
        for prepared: [PreparedPDFSection],
        at now: Date
    ) throws -> [RevisionReadSeed?] {
        guard let store, let document else {
            throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
        }
        let priorSections = try store.sections(documentId: document.id)
        let priorReads = try store.readItems(documentId: document.id)
        let readByID = Dictionary(uniqueKeysWithValues: priorReads.map { ($0.id, $0) })
        let readBySectionID = Dictionary(uniqueKeysWithValues: priorReads.compactMap { read in
            read.sectionId.map { ($0, read) }
        })
        let priorSectionIDs = Set(priorSections.map(\.id))

        // Original membership wins for progress lineage. A proof-created split
        // child has no old membership, so its retained sectionId supplies it.
        var lineageByBlockID: [String: String] = [:]
        for section in priorSections.sorted(by: { $0.ordinal < $1.ordinal }) {
            for blockID in section.blockIds where lineageByBlockID[blockID] == nil {
                lineageByBlockID[blockID] = section.id
            }
        }
        for block in blocks where lineageByBlockID[block.id] == nil {
            if let sectionID = block.sectionId, priorSectionIDs.contains(sectionID) {
                lineageByBlockID[block.id] = sectionID
            }
        }

        let priorIndexByBlockID: [String: Int] = Dictionary(
            uniqueKeysWithValues: priorSections.flatMap { section in
                section.blockIds.enumerated().map { offset, id in (id, offset) }
            })
        let sources: [PriorPDFReadProgress] = priorSections.compactMap { section in
            guard let read = section.readItemId.flatMap({ readByID[$0] })
                    ?? readBySectionID[section.id] else { return nil }
            let relevant = blocks
                .filter { lineageByBlockID[$0.id] == section.id }
                .sorted { lhs, rhs in
                    switch (lhs.canonicalRange?.location, rhs.canonicalRange?.location) {
                    case let (left?, right?) where left != right:
                        return left < right
                    default:
                        let left = priorIndexByBlockID[lhs.id] ?? lhs.ordinal
                        let right = priorIndexByBlockID[rhs.id] ?? rhs.ordinal
                        return left == right ? lhs.ordinal < rhs.ordinal : left < right
                    }
                }
            let order = Dictionary(uniqueKeysWithValues: relevant.enumerated().map { ($0.element.id, $0.offset) })
            guard read.status != .completed else {
                return PriorPDFReadProgress(
                    section: section,
                    read: read,
                    orderByBlockID: order,
                    cursorBlockID: nil,
                    cursorOffsetInBlock: 0)
            }

            let cursor: Int
            if read.lastCharOffset >= 0 {
                cursor = read.lastCharOffset
            } else {
                let anchors = Ledger.tokenize(read.body).anchors
                cursor = anchors.indices.contains(read.lastTokenIndex)
                    ? anchors[read.lastTokenIndex]
                    : 0
            }
            let containing = relevant.first { block in
                guard let range = block.canonicalRange else { return false }
                return range.location <= cursor && range.upperBound > cursor
            }
            let preceding = relevant
                .filter { ($0.canonicalRange?.location ?? Int.max) <= cursor }
                .max { ($0.canonicalRange?.location ?? Int.min) < ($1.canonicalRange?.location ?? Int.min) }
            let cursorBlock = containing ?? preceding ?? relevant.first
            let offset = cursorBlock.flatMap { block in
                block.canonicalRange.map { range in
                    min(
                        max(0, cursor - range.location),
                        max(0, (block.readingText as NSString).length - 1))
                }
            } ?? 0
            return PriorPDFReadProgress(
                section: section,
                read: read,
                orderByBlockID: order,
                cursorBlockID: cursorBlock?.id,
                cursorOffsetInBlock: offset)
        }
        let sourceBySectionID = Dictionary(uniqueKeysWithValues: sources.map { ($0.section.id, $0) })

        // Every old read identity may survive in exactly one new section. On a
        // split, an active identity follows its cursor half; otherwise an
        // explicit stable plan identity wins. A merge still keeps its first
        // plan identity while folding all contributing progress into it.
        var ownerByReadID: [String: Int] = [:]
        for source in sources {
            let candidates = prepared.indices.filter { index in
                prepared[index].plan.blockIds.contains {
                    lineageByBlockID[$0] == source.section.id
                }
            }
            guard !candidates.isEmpty else { continue }
            let cursorOwner = source.cursorBlockID.flatMap { cursorID in
                candidates.first { prepared[$0].plan.blockIds.contains(cursorID) }
            }
            let explicitOwner = candidates.first {
                prepared[$0].plan.readItemId == source.read.id
            }
            ownerByReadID[source.read.id] = cursorOwner ?? explicitOwner ?? candidates[0]
        }

        return prepared.indices.map { index -> RevisionReadSeed? in
            let value = prepared[index]
            let contributing = sources.filter { source in
                value.assembly.blocks.contains {
                    lineageByBlockID[$0.id] == source.section.id
                }
            }
            let owned = sources.filter { ownerByReadID[$0.read.id] == index }
            let cursorIdentityReassignedByProofMove = owned.first { source in
                guard source.section.id != value.plan.id,
                      let cursorID = source.cursorBlockID,
                      value.plan.blockIds.contains(cursorID),
                      let currentBlock = blocks.first(where: { $0.id == cursorID })
                else { return false }
                // Section Review merges group blocks without changing their
                // durable sectionId and intentionally keep the first plan's read
                // identity. A Proof move changes sectionId at the boundary; in
                // that case the active identity must follow its cursor block.
                return currentBlock.sectionId == value.plan.id
            }?.read
            let explicitIdentity = value.plan.readItemId.flatMap { id in
                owned.first(where: { $0.read.id == id })?.read
            }
            let identity = cursorIdentityReassignedByProofMove
                ?? explicitIdentity
                ?? owned.first(where: { source in
                    source.cursorBlockID.map(value.plan.blockIds.contains) ?? false
                })?.read
                ?? owned.sorted(by: { $0.section.ordinal < $1.section.ordinal }).first?.read

            var firstIncompleteOffset: Int?
            var progressStyle: ReadItem?
            for assembledBlock in value.assembly.blocks {
                guard let sectionID = lineageByBlockID[assembledBlock.id],
                      let source = sourceBySectionID[sectionID] else {
                    firstIncompleteOffset = assembledBlock.canonicalRange?.location ?? 0
                    break
                }
                if source.read.status == .completed { continue }
                guard let cursorID = source.cursorBlockID,
                      let cursorOrder = source.orderByBlockID[cursorID],
                      let blockOrder = source.orderByBlockID[assembledBlock.id] else {
                    firstIncompleteOffset = assembledBlock.canonicalRange?.location ?? 0
                    progressStyle = source.read
                    break
                }
                if blockOrder < cursorOrder { continue }
                let blockStart = assembledBlock.canonicalRange?.location ?? 0
                if blockOrder == cursorOrder {
                    firstIncompleteOffset = blockStart + min(
                        source.cursorOffsetInBlock,
                        max(0, (assembledBlock.readingText as NSString).length - 1))
                } else {
                    firstIncompleteOffset = blockStart
                }
                progressStyle = source.read
                break
            }

            let isCompleted = firstIncompleteOffset == nil
            let completionDates = contributing.compactMap(\.read.completedAt)
            let unionPinned = contributing.count > 1 && contributing.contains(where: { $0.read.isPinned })
            return RevisionReadSeed(
                identity: identity,
                progressStyle: progressStyle ?? identity,
                status: isCompleted ? .completed : .active,
                completedAt: isCompleted ? (completionDates.max() ?? now) : nil,
                charOffset: firstIncompleteOffset ?? max(0, (value.assembly.text as NSString).length - 1),
                isPinned: identity?.isPinned == true || unionPinned)
        }
    }

    // MARK: Helpers

    private func normalizeBlockOrdinals(_ values: inout [DocumentBlock]) {
        for index in values.indices {
            values[index].ordinal = index
        }
    }

    /// Section Review is intentionally editable, so returning to Proof must not
    /// throw away custom titles, inclusion choices, or section order. Structural
    /// block edits update only the affected membership and then refresh derived
    /// page/word metadata from the canonical Proof order.
    private func reconcileSectionPlansAfterMove(
        movedBlockID: String,
        crossedBlockID: String
    ) {
        guard !sectionPlans.isEmpty else { return }
        var plans = sectionPlans
        guard let sourcePlanIndex = plans.firstIndex(where: { $0.blockIds.contains(movedBlockID) }),
              let destinationPlanIndex = plans.firstIndex(where: { $0.blockIds.contains(crossedBlockID) })
        else { return }

        plans[sourcePlanIndex].origin = .manual
        if sourcePlanIndex != destinationPlanIndex {
            plans[sourcePlanIndex].blockIds.removeAll { $0 == movedBlockID }
            plans[destinationPlanIndex].blockIds.append(movedBlockID)
            plans[destinationPlanIndex].origin = .manual
        }
        refreshSectionPlanMetadata(&plans, removingEmptyPlans: true)
        sectionPlans = plans
    }

    private func reconcileSectionPlansAfterMerge(
        keptBlockID: String,
        removedBlockID: String
    ) {
        guard !sectionPlans.isEmpty else { return }
        var plans = sectionPlans
        guard let keptPlanIndex = plans.firstIndex(where: { $0.blockIds.contains(keptBlockID) })
        else { return }
        plans[keptPlanIndex].origin = .manual
        for index in plans.indices {
            plans[index].blockIds.removeAll { $0 == removedBlockID }
        }
        refreshSectionPlanMetadata(&plans, removingEmptyPlans: true)
        sectionPlans = plans
    }

    private func reconcileSectionPlansAfterSplit(
        originalBlockID: String,
        insertedBlockID: String
    ) {
        guard !sectionPlans.isEmpty else { return }
        var plans = sectionPlans
        guard let planIndex = plans.firstIndex(where: { $0.blockIds.contains(originalBlockID) }),
              let originalIndex = plans[planIndex].blockIds.firstIndex(of: originalBlockID)
        else { return }
        plans[planIndex].blockIds.insert(insertedBlockID, at: originalIndex + 1)
        plans[planIndex].origin = .manual
        refreshSectionPlanMetadata(&plans, removingEmptyPlans: true)
        sectionPlans = plans
    }

    private func refreshSectionPlanMetadata() {
        var plans = sectionPlans
        refreshSectionPlanMetadata(&plans, removingEmptyPlans: false)
        sectionPlans = plans
    }

    private func refreshSectionPlanMetadata(
        _ plans: inout [PDFSectionPlan],
        removingEmptyPlans: Bool
    ) {
        let orderByID = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($0.element.id, $0.offset) })
        let blockByID = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
        for index in plans.indices {
            plans[index].blockIds = plans[index].blockIds
                .filter { blockByID[$0] != nil }
                .sorted { (orderByID[$0] ?? Int.max) < (orderByID[$1] ?? Int.max) }
            let assigned = plans[index].blockIds.compactMap { blockByID[$0] }
            if !assigned.isEmpty {
                plans[index].pageStart = assigned.map(\.pageStart).min() ?? plans[index].pageStart
                plans[index].pageEnd = assigned.map(\.pageEnd).max() ?? plans[index].pageEnd
            }
            plans[index].wordCount = assigned
                .filter { !$0.isExcluded }
                .reduce(0) { $0 + $1.wordCount }
        }
        if removingEmptyPlans {
            plans.removeAll { $0.blockIds.isEmpty }
        }
        for index in plans.indices { plans[index].ordinal = index }
    }

    private func shiftedCanonicalRange(
        _ original: UTF16TextRange?,
        by slice: NSRange
    ) -> UTF16TextRange? {
        guard let original,
              slice.location != NSNotFound,
              slice.length > 0 else { return nil }
        return UTF16TextRange(
            location: original.location + slice.location,
            length: slice.length)
    }

    /// Preserve exact word placement only when every retained alignment lies in
    /// the selected UTF-16 slice. Otherwise both halves deliberately fall back
    /// to their original block envelope instead of claiming false precision.
    private func sourceRegions(
        _ regions: [SourceRegion],
        within segment: NSRange
    ) -> [SourceRegion] {
        guard segment.location != NSNotFound, segment.length > 0 else {
            return regions.map { region in
                var block = region
                block.granularity = .block
                block.wordAlignments = []
                return block
            }
        }
        return regions.compactMap { region in
            var sliced = region
            let overlap: NSRange
            if let readingRange = region.readingRange {
                let represented = NSRange(
                    location: readingRange.location,
                    length: readingRange.length)
                overlap = NSIntersectionRange(represented, segment)
                guard overlap.length > 0 else { return nil }
                sliced.readingRange = UTF16TextRange(
                    location: overlap.location - segment.location,
                    length: overlap.length)
                if let original = region.originalReadingRange {
                    let baseline = NSRange(
                        location: original.location,
                        length: original.length)
                    let baselineOverlap = NSIntersectionRange(baseline, segment)
                    sliced.originalReadingRange = baselineOverlap.length > 0
                        ? UTF16TextRange(
                            location: baselineOverlap.location - segment.location,
                            length: baselineOverlap.length)
                        : nil
                }
            } else {
                // Legacy imports did not persist regional spans. Retain their
                // source envelope, but do not invent an exact reading range.
                overlap = segment
                sliced.readingRange = nil
            }
            guard region.granularity == .word else {
                sliced.granularity = .block
                sliced.wordAlignments = []
                return sliced
            }
            let aligned = region.wordAlignments.compactMap { alignment -> SourceWordAlignment? in
                let range = NSRange(
                    location: alignment.readingRange.location,
                    length: alignment.readingRange.length)
                guard range.location >= overlap.location,
                      NSMaxRange(range) <= NSMaxRange(overlap) else { return nil }
                var shifted = alignment
                shifted.readingRange.location -= segment.location
                return shifted
            }
            sliced.wordAlignments = aligned
            if aligned.isEmpty {
                sliced.granularity = .block
            } else {
                sliced.granularity = .word
                sliced.rects = aligned.map(\.rect)
            }
            return sliced
        }
    }

    private func mergedSourceRegions(
        first: [SourceRegion],
        second: [SourceRegion],
        secondUTF16Offset: Int
    ) -> [SourceRegion] {
        let retainedFirst = first.map { region -> SourceRegion in
            var retained = region
            guard region.granularity == .word else {
                retained.wordAlignments = []
                retained.granularity = .block
                return retained
            }
            return retained
        }
        let shiftedSecond = second.map { region -> SourceRegion in
            var shifted = region
            if var range = shifted.readingRange {
                range.location += secondUTF16Offset
                shifted.readingRange = range
            }
            if var baseline = shifted.originalReadingRange {
                baseline.location += secondUTF16Offset
                shifted.originalReadingRange = baseline
            }
            guard region.granularity == .word else {
                shifted.wordAlignments = []
                shifted.granularity = .block
                return shifted
            }
            shifted.wordAlignments = region.wordAlignments.map { alignment in
                var copy = alignment
                copy.readingRange.location += secondUTF16Offset
                return copy
            }
            return shifted
        }
        return retainedFirst + shiftedSecond
    }

    private func handleCancellation() {
        guard document != nil else {
            close()
            return
        }
        showingDiscardConfirmation = true
    }

    /// Filesystem and SQLite form one logical delete. Rename the app-owned
    /// directory to a same-volume quarantine first, commit SQLite, restore the
    /// rename on any database failure, then reap the quarantine out of band.
    private func deleteDocumentAndOwnedFiles(_ value: ImportedDocument) async throws {
        guard let store else {
            throw PDFImportError.fileAccess(
                "Skim’s document library is unavailable, so this PDF was not removed.")
        }
        let quarantined = try await sourceStager.quarantineDocumentDirectory(id: value.id)
        do {
            try store.deleteDocument(id: value.id)
        } catch {
            if let quarantined {
                do {
                    try await sourceStager.restoreQuarantinedDocument(quarantined)
                } catch {
                    throw PDFImportError.fileAccess(
                        "The library update failed and Skim could not restore the PDF from its safety quarantine. The quarantined copy was preserved for recovery.")
                }
            }
            throw error
        }
        if let quarantined {
            Task { await sourceStager.removeQuarantinedDocument(quarantined) }
        }
    }

    private func presentDeletionFailure(
        _ error: Error,
        retry: @escaping @MainActor () -> Void
    ) {
        retryAction = retry
        stage = .failure(PDFImportFailure(
            title: "The PDF wasn’t removed",
            message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
            recovery: "The retained source and its reading record were left recoverable. Try again after checking available storage.",
            canRetry: true))
    }

    private func fail(
        _ error: Error,
        retry: (@MainActor () -> Void)? = nil
    ) {
        let failure = failureDescription(for: error, canRetry: retry != nil)
        retryAction = retry
        stage = .failure(failure)
        if !isRevisingReadyDocument, var document {
            // The failure screen is presentation, not a destructive lifecycle
            // state. Persist the last resumable checkpoint so a relaunch returns
            // to extraction, Proof, or section review without losing work.
            document.importState = lastGoodState
            document.failureMessage = failure.message
            document.updatedAt = Date()
            self.document = document
            try? store?.upsertDocument(document)
        }
    }

    private func fail(
        title: String,
        message: String,
        recovery: String?,
        canRetry: Bool
    ) {
        retryAction = nil
        stage = .failure(PDFImportFailure(
            title: title,
            message: message,
            recovery: recovery,
            canRetry: canRetry))
    }

    private func fail(
        title: String,
        message: String,
        recovery: String?,
        retry: @escaping @MainActor () -> Void
    ) {
        retryAction = retry
        stage = .failure(PDFImportFailure(
            title: title,
            message: message,
            recovery: recovery,
            canRetry: true))
    }

    private func failureDescription(for error: Error, canRetry: Bool) -> PDFImportFailure {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        switch error {
        case PDFImportError.copyRestricted:
            return PDFImportFailure(
                title: "The source is protected",
                message: message,
                recovery: "Skim respects the document owner’s extraction permission. Ask for an accessible copy.",
                canRetry: false)
        case PDFImportError.fileTooLarge(_, _),
             PDFImportError.pageLimitExceeded(_, _),
             PDFImportError.extractedContentLimitExceeded:
            return PDFImportFailure(
                title: "This source is beyond the local import limit",
                message: message,
                recovery: "Split the PDF into smaller volumes, then import each volume separately.",
                canRetry: false)
        case PDFDownloadError.authenticationRequired, PDFDownloadError.htmlResponse:
            return PDFImportFailure(
                title: "Attach the PDF instead",
                message: message,
                recovery: "Download the file in Safari or its signed-in app, then choose it from Files.",
                canRetry: false)
        case PDFImportError.noReadableText:
            return PDFImportFailure(
                title: "No readable thread found",
                message: message,
                recovery: "A sharper scan or an accessible text PDF may produce a better result.",
                canRetry: canRetry)
        default:
            return PDFImportFailure(
                title: "The import stopped",
                message: message,
                recovery: "Your current read was not changed.",
                canRetry: canRetry)
        }
    }

    private func restoreExtractionEnvelope(for document: ImportedDocument) {
        guard let result = loadExtractionResult(for: document) else {
            pageCount = document.pageCount
            outline = []
            return
        }
        pageCount = result.metadata.pageCount
        outline = result.metadata.outlineEntries.compactMap { entry in
            entry.pageIndex.map { PDFSectionHint(title: entry.title, pageIndex: $0, level: entry.level) }
        }
    }

    private func bestTitle(from result: PDFImportResult, fallback: String) -> String {
        if let heading = result.pages.lazy.flatMap(\.orderedBlocks).first(where: { $0.kind == .heading }) {
            let title = heading.readingText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty { return title }
        }
        return fallback.isEmpty ? "Untitled PDF" : fallback
    }

    private func bestTextSplit(in text: String) -> String.Index? {
        guard text.count >= 4 else { return nil }
        let midpoint = text.index(text.startIndex, offsetBy: text.count / 2)
        let sentenceBreaks = text.indices.filter { index in
            ".!?\n".contains(text[index])
        }
        if let nearest = sentenceBreaks.min(by: {
            text.distance(from: $0, to: midpoint).magnitude
                < text.distance(from: $1, to: midpoint).magnitude
        }) {
            return text.index(after: nearest)
        }
        return text[midpoint...].firstIndex(where: \.isWhitespace) ?? midpoint
    }

    private func union(_ rects: [NormalizedRect]) -> NormalizedRect? {
        guard let first = rects.first else { return nil }
        return rects.dropFirst().reduce(first) { current, next in
            let minX = min(current.x, next.x)
            let minY = min(current.y, next.y)
            let maxX = max(current.x + current.width, next.x + next.width)
            let maxY = max(current.y + current.height, next.y + next.height)
            return NormalizedRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    private enum SourceValidation {
        case unlocked
        case locked
        case invalid
    }

    private enum RetainedSourceIdentity: Equatable, Sendable {
        case verified
        case mismatch
        case unverifiable
        case unreadable
    }

    private func resumeVerifiedRecovery(
        _ recovered: ImportedDocument,
        source resolvedSource: URL,
        identity: RetainedSourceIdentity
    ) {
        switch identity {
        case .mismatch:
            invalidateSource(
                recovered,
                message: "The retained PDF was replaced by a different file.")
            fail(
                title: "The PDF source changed",
                message: "Skim kept the proofing record, but the retained file no longer matches the PDF it was parsed from.",
                recovery: "Import the replacement as a new PDF so its text and page positions can be checked safely.",
                canRetry: false)
            return
        case .unverifiable:
            invalidateSource(
                recovered,
                message: "The retained PDF has no saved identity hash.")
            fail(
                title: "The PDF source can’t be verified",
                message: "Skim kept the proofing record, but it can’t prove that the retained PDF is the file those page positions came from.",
                recovery: "Import the PDF again to rebuild trustworthy text-to-page positions.",
                canRetry: false)
            return
        case .unreadable:
            invalidateSource(
                recovered,
                message: "The retained PDF could not be read.")
            fail(
                title: "The PDF can’t be reopened",
                message: "Skim kept the proofing record, but its retained source could not be read.",
                recovery: "Import an accessible copy of the PDF to continue.",
                canRetry: false)
            return
        case .verified:
            break
        }

        var recovered = recovered
        if recovered.localSourcePath != resolvedSource.path {
            recovered.localSourcePath = resolvedSource.path
            recovered.updatedAt = Date()
            try? store?.upsertDocument(recovered)
        }
        let recoveredBlocks: [DocumentBlock]
        let recoveredFlags: [DocumentFlag]
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            recoveredBlocks = try store.blocks(documentId: recovered.id)
            recoveredFlags = try store.flags(documentId: recovered.id)
            if recovered.importState == .proofing || recovered.importState == .sectioning,
               recoveredBlocks.isEmpty {
                throw PDFImportError.fileAccess("The saved Proof text is missing.")
            }
        } catch {
            fail(
                title: "The saved Proof can’t be opened",
                message: error.localizedDescription,
                recovery: "The retained PDF was not changed. Free storage or restore the library, then try again.",
                retry: { [weak self] in
                    self?.resumeVerifiedRecovery(
                        recovered,
                        source: resolvedSource,
                        identity: .verified)
                })
            return
        }
        document = recovered
        sourceURL = resolvedSource
        blocks = recoveredBlocks
        flags = recoveredFlags

        switch recovered.importState {
        case .proofing, .sectioning:
            restoreExtractionEnvelope(for: recovered)
            switch sourceValidation(resolvedSource) {
            case .locked:
                stage = .passwordRequired(
                    "This protected PDF needs its password again to show the original beside your saved Proof edits.")
                return
            case .invalid:
                invalidateSource(
                    recovered,
                    message: "The retained source is no longer a readable PDF.")
                fail(
                    title: "The PDF can’t be reopened",
                    message: "Skim kept the proofing record, but its retained source is damaged or unreadable.",
                    recovery: "Import an accessible copy of the PDF to continue.",
                    canRetry: false)
                return
            case .unlocked:
                break
            }
            if recovered.importState == .sectioning {
                let savedPlans = loadSectionPlans(for: recovered)
                if savedPlans.isEmpty {
                    prepareSections()
                } else {
                    sectionPlans = savedPlans
                    stage = .sectionReview
                }
            } else {
                // Returning from Sections changes the durable lifecycle back to
                // proofing, but the section draft remains valid and should be
                // waiting when the reader visits Sections again after relaunch.
                sectionPlans = loadSectionPlans(for: recovered)
                stage = .proof
            }
        case .provisional, .extracting:
            checkpointPages = loadCheckpointPages(for: recovered)
            extractStagedSource(password: nil)
        case .ready, .failed, .cancelled:
            close()
        }
    }

    private func openVerifiedProof(_ ready: ImportedDocument, source resolvedSource: URL) {
        var ready = ready
        if ready.localSourcePath != resolvedSource.path {
            ready.localSourcePath = resolvedSource.path
            ready.updatedAt = Date()
            try? store?.upsertDocument(ready)
        }
        let readyBlocks: [DocumentBlock]
        let readyFlags: [DocumentFlag]
        do {
            guard let store else {
                throw PDFImportError.fileAccess("Skim’s document library is unavailable.")
            }
            readyBlocks = try store.blocks(documentId: ready.id)
            readyFlags = try store.flags(documentId: ready.id)
            guard !readyBlocks.isEmpty else {
                throw PDFImportError.fileAccess("The approved Proof text is missing.")
            }
        } catch {
            fail(
                title: "The approved Proof can’t be opened",
                message: error.localizedDescription,
                recovery: "Your existing reads were not changed. Free storage or restore the library, then try again.",
                retry: { [weak self] in
                    self?.openVerifiedProof(ready, source: resolvedSource)
                })
            return
        }
        document = ready
        sourceURL = resolvedSource
        blocks = readyBlocks
        flags = readyFlags
        restoreExtractionEnvelope(for: ready)
        pageCount = max(pageCount, ready.pageCount)
        switch sourceValidation(resolvedSource) {
        case .locked:
            stage = .passwordRequired(
                "Enter this protected PDF’s password to review the original beside its saved reading text.")
        case .invalid:
            invalidateSource(
                ready,
                message: "The retained source is no longer a readable PDF.")
            fail(
                title: "The PDF can’t be reopened",
                message: "This reading copy is safe, but its retained PDF source is damaged or unreadable.",
                recovery: "The parsed sections remain available in your library.",
                canRetry: false)
        case .unlocked:
            stage = .proof
        }
    }

    nonisolated private static func verifyRetainedSource(
        at url: URL,
        expectedSHA256: String?,
        permitsMissingHash: Bool
    ) async -> RetainedSourceIdentity {
        guard let expectedSHA256, !expectedSHA256.isEmpty else {
            return permitsMissingHash ? .verified : .unverifiable
        }
        let worker = Task.detached(priority: .userInitiated) {
            try fileSHA256(at: url)
        }
        do {
            let actual = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }
            return actual == expectedSHA256 ? .verified : .mismatch
        } catch {
            return .unreadable
        }
    }

    nonisolated private static func fileSHA256(at url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while true {
            try Task.checkCancellation()
            let data = try handle.read(upToCount: 256 * 1_024) ?? Data()
            if data.isEmpty { break }
            digest.update(data: data)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func sourceValidation(_ url: URL?) -> SourceValidation {
        guard let url, let source = PDFDocument(url: url) else { return .invalid }
        return source.isLocked ? .locked : .unlocked
    }

    private func sourceUnlocks(with password: String) -> Bool {
        guard let sourceURL,
              let source = PDFDocument(url: sourceURL) else { return false }
        if !source.isLocked { return true }
        return source.unlock(withPassword: password) && !source.isLocked
    }

    private func invalidateSource(_ value: ImportedDocument, message: String) {
        let invalid = persistMissingSource(value, message: message)
        document = invalid
        sourceURL = nil
    }

    @discardableResult
    private func persistMissingSource(
        _ value: ImportedDocument,
        message: String
    ) -> ImportedDocument {
        var invalid = value
        invalid.sourceAvailability = .missing
        invalid.failureMessage = message
        invalid.updatedAt = Date()
        if invalid.importState != .ready {
            invalid.importState = .failed
        }
        try? store?.upsertDocument(invalid)
        return invalid
    }

    private func canonicalSourceURL(for document: ImportedDocument) -> URL? {
        guard document.sourceAvailability == .retained,
              UUID(uuidString: document.id) != nil,
              let root = documentsDirectory else { return nil }
        let directory = root
            .appendingPathComponent(document.id, isDirectory: true)
            .standardizedFileURL
        guard directory.deletingLastPathComponent() == root else { return nil }
        let source = directory.appendingPathComponent("source.pdf").standardizedFileURL
        guard let values = try? source.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true else { return nil }
        return source
    }

    private func inferTableOfContentsHints(from blocks: [DocumentBlock]) -> [PDFSectionHint] {
        let ordered = blocks.sorted { $0.ordinal < $1.ordinal }
        guard let contentsIndex = ordered.firstIndex(where: {
            let value = $0.readingText.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            return value == "contents" || value == "table of contents"
        }) else { return [] }
        return ordered.dropFirst(contentsIndex + 1).prefix(80).compactMap { block in
            let text = block.readingText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let match = text.range(of: #"^(.*?)[ .·]{2,}([0-9]{1,4})$"#, options: .regularExpression),
                  match == text.startIndex..<text.endIndex,
                  let pageString = text.split(whereSeparator: { !$0.isNumber }).last,
                  let printedPage = Int(pageString) else { return nil }
            let title = text.replacingOccurrences(
                of: #"[ .·]+[0-9]{1,4}$"#,
                with: "",
                options: .regularExpression)
            return PDFSectionHint(
                title: title,
                pageIndex: max(0, min(pageCount - 1, printedPage - 1)),
                level: 1)
        }
    }

    /// Rebuild ready-document plans from the live canonical block order while
    /// retaining stable section/read identities. This is what makes structural
    /// Proof edits (split, merge, include, and move) survive re-approval.
    private func reconciledSectionPlans(
        _ existing: [DocumentSection]
    ) -> [PDFSectionPlan] {
        let sections = existing.sorted { $0.ordinal < $1.ordinal }
        let sectionIDs = Set(sections.map(\.id))
        var previousMembership: [String: String] = [:]
        for section in sections {
            for blockID in section.blockIds where previousMembership[blockID] == nil {
                previousMembership[blockID] = section.id
            }
        }
        let ordered = blocks.sorted { lhs, rhs in
            lhs.ordinal == rhs.ordinal ? lhs.id < rhs.id : lhs.ordinal < rhs.ordinal
        }
        var assignments: [String: String] = [:]

        for block in ordered {
            if let sectionID = block.sectionId, sectionIDs.contains(sectionID) {
                assignments[block.id] = sectionID
            } else if let sectionID = previousMembership[block.id] {
                assignments[block.id] = sectionID
            }
        }

        for block in ordered where assignments[block.id] == nil {
            let containing = sections.filter {
                $0.pageStart <= block.pageStart && $0.pageEnd >= block.pageStart
            }
            let nearest = (containing.isEmpty ? sections : containing).min { lhs, rhs in
                let leftDistance = min(
                    abs(lhs.pageStart - block.pageStart),
                    abs(lhs.pageEnd - block.pageStart))
                let rightDistance = min(
                    abs(rhs.pageStart - block.pageStart),
                    abs(rhs.pageEnd - block.pageStart))
                return leftDistance == rightDistance
                    ? lhs.ordinal < rhs.ordinal
                    : leftDistance < rightDistance
            }
            if let nearest { assignments[block.id] = nearest.id }
        }

        return sections.map { section in
            let assigned = ordered.filter { assignments[$0.id] == section.id }
            var plan = PDFSectionPlan(section: section)
            plan.blockIds = assigned.map(\.id)
            if !assigned.isEmpty {
                plan.pageStart = assigned.map(\.pageStart).min() ?? section.pageStart
                plan.pageEnd = assigned.map(\.pageEnd).max() ?? section.pageEnd
            }
            plan.wordCount = assigned
                .filter { !$0.isExcluded }
                .reduce(0) { $0 + $1.wordCount }
            return plan
        }
    }

    private func clearTransientState() {
        document = nil
        blocks = []
        flags = []
        sectionPlans = []
        sourceURL = nil
        pageCount = 0
        outline = []
        checkpointPages = []
        isProofWorking = false
        proofNotice = nil
        showingReplaceConfirmation = false
        password = nil
        isRevisingReadyDocument = false
        lastGoodState = .provisional
    }

    private func beginNewSession() {
        cancelPendingPersistence()
        proofTask?.cancel()
        proofTask = nil
        finalizationTask?.cancel()
        finalizationTask = nil
        proofWorkID = nil
        isProofWorking = false
        sessionID = UUID()
    }

    private func cancelPendingPersistence() {
        cancelPendingProofBlockSaves()
        sectionPlanSaveTask?.cancel()
        sectionPlanSaveTask = nil
        hasPendingSectionPlanSave = false
    }

    private func sessionMatches(_ expected: UUID, documentID: String) -> Bool {
        sessionID == expected && document?.id == documentID
    }

    private func checkpointURL(for document: ImportedDocument) -> URL? {
        canonicalSourceURL(for: document)?
            .deletingLastPathComponent()
            .appendingPathComponent("checkpoint-pages.json")
    }

    private func checkpointDirectoryURL(for document: ImportedDocument) -> URL? {
        canonicalSourceURL(for: document)?
            .deletingLastPathComponent()
            .appendingPathComponent("checkpoint-pages", isDirectory: true)
    }

    private func extractionResultURL(for document: ImportedDocument) -> URL? {
        canonicalSourceURL(for: document)?
            .deletingLastPathComponent()
            .appendingPathComponent("extraction-result.json")
    }

    private func sectionPlansURL(for document: ImportedDocument) -> URL? {
        canonicalSourceURL(for: document)?
            .deletingLastPathComponent()
            .appendingPathComponent("section-plans.json")
    }

    private func removeCompletedImportArtifacts(for document: ImportedDocument) {
        let urls = [
            checkpointURL(for: document),
            checkpointDirectoryURL(for: document),
            extractionResultURL(for: document),
            sectionPlansURL(for: document),
        ].compactMap { $0 }
        Task.detached(priority: .utility) {
            let fileManager = FileManager.default
            for url in urls where fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    private struct PersistedSectionPlanEnvelope: Codable, Sendable {
        var version: Int
        var blockRevision: String
        var plans: [PDFSectionPlan]
    }

    private func scheduleSectionPlanPersistenceIfPossible() {
        guard !isRevisingReadyDocument,
              let document,
              stage == .proof || stage == .sectionReview
                || document.importState == .proofing || document.importState == .sectioning,
              sectionPlansAreCurrent(sectionPlans),
              sectionPlansURL(for: document) != nil else { return }
        hasPendingSectionPlanSave = true
        sectionPlanSaveTask?.cancel()
        let expectedSessionID = sessionID
        let expectedDocumentID = document.id
        sectionPlanSaveTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(320))
            } catch {
                return
            }
            guard let self,
                  self.sessionMatches(expectedSessionID, documentID: expectedDocumentID)
            else { return }
            _ = self.persistSectionPlansNow()
        }
    }

    @discardableResult
    private func persistSectionPlansNow() -> Bool {
        sectionPlanSaveTask?.cancel()
        sectionPlanSaveTask = nil
        guard !isRevisingReadyDocument else {
            hasPendingSectionPlanSave = false
            return true
        }
        guard let document,
              stage == .proof || stage == .sectionReview
                || document.importState == .proofing || document.importState == .sectioning,
              sectionPlansAreCurrent(sectionPlans),
              let url = sectionPlansURL(for: document) else {
            hasPendingSectionPlanSave = false
            return true
        }
        do {
            let envelope = PersistedSectionPlanEnvelope(
                version: 2,
                blockRevision: blockRevisionFingerprint(),
                plans: sectionPlans)
            let data = try Self.encoder.encode(envelope)
            try data.write(
                to: url,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            hasPendingSectionPlanSave = false
            return true
        } catch {
            hasPendingSectionPlanSave = true
            presentProofNotice(
                title: "These section changes weren’t saved",
                message: "Your Proof edits are safe, but Skim kept the last durable section plan. Check available storage, then make the section change again before closing.")
            return false
        }
    }

    private func flushPendingSectionPlans() -> Bool {
        sectionPlanSaveTask?.cancel()
        sectionPlanSaveTask = nil
        guard hasPendingSectionPlanSave else { return true }
        return persistSectionPlansNow()
    }

    private func loadSectionPlans(for document: ImportedDocument) -> [PDFSectionPlan] {
        guard let url = sectionPlansURL(for: document),
              let data = Self.readArtifactData(at: url, maximumBytes: 8 * 1_024 * 1_024)
        else { return [] }

        if let envelope = try? Self.decoder.decode(PersistedSectionPlanEnvelope.self, from: data),
           envelope.version == 2,
           envelope.blockRevision == blockRevisionFingerprint(),
           sectionPlansAreCurrent(envelope.plans) {
            return envelope.plans
        }

        // Version-one artifacts were a bare plan array. Accept one only when it
        // exactly covers today's readable block identities; otherwise regenerate
        // rather than resurrecting a stale pre-split/pre-merge section map.
        if let legacy = try? Self.decoder.decode([PDFSectionPlan].self, from: data),
           sectionPlansAreCurrent(legacy) {
            return legacy
        }
        return []
    }

    private func sectionPlansAreCurrent(_ plans: [PDFSectionPlan]) -> Bool {
        guard !plans.isEmpty else { return false }
        let planned = plans.flatMap(\.blockIds)
        guard Set(planned).count == planned.count else { return false }
        let current = Set(blocks.map(\.id))
        let readable = blocks.filter {
            !$0.isExcluded && !$0.readingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let plannedIDs = Set(planned)
        return plannedIDs.isSubset(of: current)
            && Set(readable.map(\.id)).isSubset(of: plannedIDs)
    }

    private func blockRevisionFingerprint() -> String {
        var hasher = SHA256()
        for block in blocks {
            let isReadable = !block.readingText
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
            let fields = [
                block.id,
                String(block.ordinal),
                block.isExcluded ? "1" : "0",
                isReadable ? "1" : "0"
            ]
            for field in fields {
                hasher.update(data: Data(field.utf8))
                hasher.update(data: Data([0]))
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func loadCheckpointPages(for document: ImportedDocument) -> [PDFPageExtraction] {
        // The SQLite checkpoint is the commit record. A page artifact can land
        // just before a crash, so never trust files beyond that committed page,
        // and never resume page artifacts until the retained source has a hash.
        guard document.checkpointPage >= 0,
              let expectedHash = document.sourceFileHash,
              !expectedHash.isEmpty else { return [] }
        var byPageIndex: [Int: PDFPageExtraction] = [:]

        // Compatibility with imports checkpointed by the original aggregate
        // writer before per-page artifacts were introduced. Merge both formats:
        // a migrated import may contain an old prefix plus newer page files.
        if let url = checkpointURL(for: document),
           let data = Self.readArtifactData(at: url, maximumBytes: 256 * 1_024 * 1_024),
           let pages = try? Self.decoder.decode([PDFPageExtraction].self, from: data) {
            for page in pages where page.pageIndex <= document.checkpointPage {
                byPageIndex[page.pageIndex] = page
            }
        }

        if let directory = checkpointDirectoryURL(for: document),
           let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]) {
            let pages = files
                .filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .compactMap { url -> PDFPageExtraction? in
                    guard let data = Self.readArtifactData(
                        at: url,
                        maximumBytes: 32 * 1_024 * 1_024) else { return nil }
                    if let envelope = try? Self.decoder.decode(
                        PDFImportCheckpoint.self,
                        from: data) {
                        guard envelope.sourceSHA256 == expectedHash,
                              envelope.completedPage.pageIndex <= document.checkpointPage,
                              envelope.nextPageIndex == envelope.completedPage.pageIndex + 1,
                              envelope.totalPages == document.pageCount else { return nil }
                        return envelope.completedPage
                    }
                    // Compatibility with the first local pre-release format.
                    // Its source is still protected by the committed SQLite hash
                    // and the off-main retained-file verification before resume.
                    guard let page = try? Self.decoder.decode(
                        PDFPageExtraction.self,
                        from: data),
                          page.pageIndex <= document.checkpointPage else { return nil }
                    return page
                }
            for page in pages { byPageIndex[page.pageIndex] = page }
        }

        // Only a contiguous prefix is safe to hand to the extractor. A torn or
        // manually disturbed checkpoint never causes later pages to masquerade
        // as completed earlier work.
        var contiguous: [PDFPageExtraction] = []
        while contiguous.count <= document.checkpointPage,
              let page = byPageIndex[contiguous.count] {
            contiguous.append(page)
        }
        return contiguous
    }

    private func writeExtractionResult(_ result: PDFImportResult, for document: ImportedDocument) throws {
        guard let url = extractionResultURL(for: document) else { return }
        let data = try Self.encoder.encode(result)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func loadExtractionResult(for document: ImportedDocument) -> PDFImportResult? {
        guard let url = extractionResultURL(for: document),
              let data = Self.readArtifactData(at: url, maximumBytes: 256 * 1_024 * 1_024)
        else { return nil }
        return try? Self.decoder.decode(PDFImportResult.self, from: data)
    }

    private static func readArtifactData(at url: URL, maximumBytes: Int) -> Data? {
        guard maximumBytes > 0,
              let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey,
                .isSymbolicLinkKey,
                .fileSizeKey,
              ]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              let size = values.fileSize,
              size >= 0,
              size <= maximumBytes else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// Filesystem work stays off the main actor. Every destructive call is scoped to
/// one validated document-id directory under the fixed Application Support root.
private actor PDFSourceStager {
    struct QuarantinedDocument: Sendable {
        let original: URL
        let quarantine: URL
    }

    let root: URL

    init(root: URL) { self.root = root.standardizedFileURL }

    func stageExternalFile(
        _ source: URL,
        documentID: String,
        maximumBytes: Int64
    ) throws -> URL {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let (partial, destination) = try prepareAdoptionPaths(documentID: documentID)
        var didFinish = false
        defer {
            if !didFinish {
                try? FileManager.default.removeItem(at: partial)
            }
        }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var copyError: Error?
        coordinator.coordinate(
            readingItemAt: source,
            options: .withoutChanges,
            error: &coordinationError
        ) { coordinatedURL in
            do {
                let values = try coordinatedURL.resourceValues(
                    forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true else {
                    throw PDFImportError.fileAccess("The selected item is not a regular file.")
                }
                if let size = values.fileSize, Int64(size) > maximumBytes {
                    throw PDFImportError.fileTooLarge(
                        actualBytes: Int64(size),
                        limitBytes: maximumBytes)
                }
                guard FileManager.default.createFile(
                    atPath: partial.path,
                    contents: nil,
                    attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
                else { throw CocoaError(.fileWriteUnknown) }

                let input = try FileHandle(forReadingFrom: coordinatedURL)
                let output = try FileHandle(forWritingTo: partial)
                defer {
                    try? input.close()
                    try? output.close()
                }
                var copied: Int64 = 0
                while true {
                    try Task.checkCancellation()
                    let chunk = try input.read(upToCount: 256 * 1_024) ?? Data()
                    if chunk.isEmpty { break }
                    copied += Int64(chunk.count)
                    guard copied <= maximumBytes else {
                        throw PDFImportError.fileTooLarge(
                            actualBytes: copied,
                            limitBytes: maximumBytes)
                    }
                    try output.write(contentsOf: chunk)
                }
                try output.synchronize()
            } catch {
                try? FileManager.default.removeItem(at: partial)
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        try protect(partial)
        try FileManager.default.moveItem(at: partial, to: destination)
        didFinish = true
        return destination
    }

    func adoptDownloadedFile(_ temporary: URL, documentID: String) throws -> URL {
        // Ownership transfers at entry. Every exit path either moves the file
        // into the document directory or removes the still-owned temp artifact.
        defer {
            if FileManager.default.fileExists(atPath: temporary.path) {
                try? FileManager.default.removeItem(at: temporary)
            }
        }
        let (partial, destination) = try prepareAdoptionPaths(documentID: documentID)
        var adoptionFinished = false
        defer {
            if !adoptionFinished {
                try? FileManager.default.removeItem(at: partial)
            }
        }
        do {
            try FileManager.default.moveItem(at: temporary, to: partial)
        } catch {
            // A provider/cross-volume move is allowed to fail. Ensure any
            // implementation-specific remnant cannot poison the copy fallback.
            try? FileManager.default.removeItem(at: partial)
            try FileManager.default.copyItem(at: temporary, to: partial)
        }
        try protect(partial)
        // `partial` and `source.pdf` share a directory, so this final rename is
        // atomic. Readers can observe either no source or the complete source,
        // never a partially copied download.
        try FileManager.default.moveItem(at: partial, to: destination)
        adoptionFinished = true
        return destination
    }

    /// Move an app-owned document directory out of the live namespace without
    /// deleting it. The caller commits SQLite next, then either restores this
    /// rename on failure or removes the quarantine after success.
    func quarantineDocumentDirectory(id: String) throws -> QuarantinedDocument? {
        guard let original = validatedDirectory(id: id) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        guard FileManager.default.fileExists(atPath: original.path) else { return nil }
        let quarantine = root.appendingPathComponent(
            ".quarantine-\(id)-\(UUID().uuidString)",
            isDirectory: true)
        try FileManager.default.moveItem(at: original, to: quarantine)
        return QuarantinedDocument(original: original, quarantine: quarantine)
    }

    func restoreQuarantinedDocument(_ move: QuarantinedDocument) throws {
        guard move.original.deletingLastPathComponent().standardizedFileURL == root,
              move.quarantine.deletingLastPathComponent().standardizedFileURL == root,
              !FileManager.default.fileExists(atPath: move.original.path)
        else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.moveItem(at: move.quarantine, to: move.original)
    }

    func removeQuarantinedDocument(_ move: QuarantinedDocument) {
        guard move.quarantine.deletingLastPathComponent().standardizedFileURL == root else { return }
        try? FileManager.default.removeItem(at: move.quarantine)
    }

    func writeCheckpointPage(_ checkpoint: PDFImportCheckpoint, documentID: String) throws {
        guard let documentDirectory = validatedDirectory(id: documentID) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let directory = documentDirectory
            .appendingPathComponent("checkpoint-pages", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(checkpoint)
        let filename = String(
            format: "%06d.json",
            max(0, checkpoint.completedPage.pageIndex))
        try data.write(
            to: directory.appendingPathComponent(filename),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func prepareAdoptionPaths(documentID: String) throws -> (partial: URL, destination: URL) {
        guard let directory = validatedDirectory(id: documentID) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let destination = directory.appendingPathComponent("source.pdf")
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            // Adoption is only valid for a fresh document UUID. Silently
            // replacing an existing retained source would destroy recoverable
            // user data if two sessions ever collided.
            throw CocoaError(.fileWriteFileExists)
        }
        let partial = directory.appendingPathComponent(
            ".source-\(UUID().uuidString).partial")
        return (partial, destination)
    }

    private func validatedDirectory(id: String) -> URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        let candidate = root.appendingPathComponent(id, isDirectory: true).standardizedFileURL
        guard candidate.deletingLastPathComponent() == root else { return nil }
        return candidate
    }

    private func protect(_ url: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path)
    }
}
