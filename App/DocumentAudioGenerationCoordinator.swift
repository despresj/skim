import AVFoundation
import Foundation
import Observation

protocol DocumentAudioDurationLoading: Sendable {
    func duration(of url: URL) async throws -> Double
}

struct AVDocumentAudioDurationLoader: DocumentAudioDurationLoading {
    func duration(of url: URL) async throws -> Double {
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        guard duration.isFinite, duration > 0 else {
            throw DocumentAudioAssetError.invalidChunk(0)
        }
        return duration
    }
}

/// Main-actor job ownership and UI projection. Text normalization, chunking,
/// transport, filesystem persistence, and media inspection remain separate
/// independently testable components.
@MainActor
@Observable
final class DocumentAudioGenerationCoordinator {
    private(set) var liveMetadata: [String: DocumentAudioMetadata] = [:]

    @ObservationIgnored private let store: SkimStore?
    @ObservationIgnored private let assets: DocumentAudioAssetStore?
    @ObservationIgnored private let speech: any SpeechGenerationService
    @ObservationIgnored private let durationLoader: any DocumentAudioDurationLoading
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var jobIDs: [String: UUID] = [:]

    let voice = VoiceConfiguration()

    init(
        store: SkimStore?,
        assets: DocumentAudioAssetStore?,
        speech: any SpeechGenerationService,
        durationLoader: any DocumentAudioDurationLoading = AVDocumentAudioDurationLoader()
    ) {
        self.store = store
        self.assets = assets
        self.speech = speech
        self.durationLoader = durationLoader
    }

    var isConfigured: Bool { assets != nil && store != nil }

    func metadata(for document: ImportedDocument) -> DocumentAudioMetadata? {
        liveMetadata[document.id] ?? document.audio
    }

    func recoverInterruptedJobs() {
        guard let store, let assets else { return }
        let documents = (try? store.readyDocuments()) ?? []
        for document in documents {
            if let metadata = document.audio { liveMetadata[document.id] = metadata }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    var manifest = try await assets.manifest(documentID: document.id)
                    if !manifest.isComplete,
                       manifest.state == .preparing || manifest.state.progress < 1 {
                        manifest = try await assets.updateState(
                            documentID: document.id,
                            state: .paused(progress: manifest.progress))
                    } else if manifest.isComplete, manifest.state != .ready {
                        manifest = try await assets.updateState(
                            documentID: document.id,
                            state: .ready)
                    }
                    self.publish(manifest.metadata(), documentID: document.id)
                } catch DocumentAudioAssetError.missingManifest {
                    // No audio has been requested for this document.
                } catch {
                    // A library projection still renders from SQLite. The next
                    // explicit Generate/Resume action performs full reconciliation.
                }
            }
        }
    }

    func generate(documentID: String) {
        guard tasks[documentID] == nil else { return }
        let jobID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.run(documentID: documentID)
            guard self.jobIDs[documentID] == jobID else { return }
            self.tasks[documentID] = nil
            self.jobIDs[documentID] = nil
        }
        jobIDs[documentID] = jobID
        tasks[documentID] = task
    }

    func cancel(documentID: String) {
        tasks[documentID]?.cancel()
    }

    func removeAudio(documentID: String) {
        let runningTask = tasks[documentID]
        runningTask?.cancel()
        tasks[documentID] = nil
        jobIDs[documentID] = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                // Wait for any in-flight response to observe cancellation before
                // deleting its manifest, preventing a late request from
                // republishing a failed/partial projection after removal.
                await runningTask?.value
                try await self.assets?.removeAudio(documentID: documentID)
                try self.store?.removeDocumentAudio(documentId: documentID)
                self.liveMetadata[documentID] = DocumentAudioMetadata(
                    state: .none,
                    voice: self.voice.voice,
                    model: self.voice.model,
                    generationVersion: DocumentAudioManifest.currentGenerationVersion,
                    updatedAt: Date())
            } catch {
                let metadata = DocumentAudioMetadata(
                    state: .failed(Self.userMessage(for: error)),
                    voice: self.voice.voice,
                    model: self.voice.model,
                    generationVersion: DocumentAudioManifest.currentGenerationVersion,
                    updatedAt: Date())
                self.publish(metadata, documentID: documentID)
            }
        }
    }

    func offlineTrack(documentID: String) async throws -> DocumentAudioOfflineTrack {
        guard let assets, let store else { throw SpeechGenerationError.notConfigured }
        let normalized = normalizedText(reads: try store.readItems(documentId: documentID))
        let chunks = DocumentAudioSemanticChunker.chunks(from: normalized)
        do {
            let track = try await assets.offlineTrack(documentID: documentID)
            guard TextHash.of(normalized) == track.manifest.normalizedTextHash else {
                throw DocumentAudioAssetError.incompatibleManifest
            }
            return track
        } catch let error as DocumentAudioAssetError {
            // Reconcile the manifest immediately so a damaged part—or text that
            // changed after generation—becomes an actionable Resume state in
            // the library instead of repeatedly presenting a broken Listen.
            if !normalized.isEmpty, !chunks.isEmpty {
                do {
                    var repaired = try await assets.prepare(
                        documentID: documentID,
                        normalizedText: normalized,
                        chunks: chunks,
                        voice: voice)
                    repaired = try await assets.updateState(
                        documentID: documentID,
                        state: .failed(error.userMessage))
                    publish(repaired.metadata(), documentID: documentID)
                } catch {
                    // Preserve and report the original lookup failure.
                }
            }
            throw error
        }
    }

    private func run(documentID: String) async {
        guard let store, let assets else {
            publishFailure(SpeechGenerationError.notConfigured, documentID: documentID)
            return
        }
        do {
            guard try store.document(id: documentID) != nil else {
                throw DocumentAudioAssetError.invalidDocumentID
            }
            let reads = try store.readItems(documentId: documentID)
            let normalized = normalizedText(reads: reads)
            guard !normalized.isEmpty else { throw DocumentAudioAssetError.emptyText }
            let chunks = DocumentAudioSemanticChunker.chunks(from: normalized)
            guard !chunks.isEmpty else { throw DocumentAudioAssetError.emptyText }

            publish(DocumentAudioMetadata(
                state: .preparing,
                voice: voice.voice,
                model: voice.model,
                generationVersion: DocumentAudioManifest.currentGenerationVersion,
                updatedAt: Date()), documentID: documentID)

            var manifest = try await assets.prepare(
                documentID: documentID,
                normalizedText: normalized,
                chunks: chunks,
                voice: voice)
            try Task.checkCancellation()
            manifest = try await assets.updateState(
                documentID: documentID,
                state: manifest.isComplete ? .ready : .generating(progress: manifest.progress))
            publish(manifest.metadata(), documentID: documentID)

            for chunk in chunks where manifest.chunks[chunk.index].status != .complete {
                try Task.checkCancellation()
                let generated = try await generateWithConservativeRetry(text: chunk.text)
                try Task.checkCancellation()
                let installed = try await assets.installChunk(
                    documentID: documentID,
                    index: chunk.index,
                    data: generated.data)
                let duration: Double
                if let suggested = generated.suggestedDuration {
                    duration = suggested
                } else {
                    duration = try await durationLoader.duration(of: installed.url)
                }
                try Task.checkCancellation()
                manifest = try await assets.markChunkComplete(
                    documentID: documentID,
                    index: chunk.index,
                    duration: duration,
                    installed: installed)
                publish(manifest.metadata(), documentID: documentID)
            }

            manifest = try await assets.updateState(documentID: documentID, state: .ready)
            publish(manifest.metadata(), documentID: documentID)
        } catch is CancellationError {
            do {
                let manifest = try await assets.manifest(documentID: documentID)
                let paused = try await assets.updateState(
                    documentID: documentID,
                    state: .paused(progress: manifest.progress))
                publish(paused.metadata(), documentID: documentID)
            } catch {
                // Cancellation before the first manifest is a clean no-op.
                liveMetadata[documentID] = nil
                try? store.removeDocumentAudio(documentId: documentID)
            }
        } catch {
            do {
                let message = Self.userMessage(for: error)
                let failed = try await assets.updateState(
                    documentID: documentID,
                    state: .failed(message))
                publish(failed.metadata(), documentID: documentID)
            } catch {
                publishFailure(error, documentID: documentID)
            }
        }
    }

    private func generateWithConservativeRetry(text: String) async throws -> GeneratedAudio {
        var attempt = 0
        while true {
            do {
                return try await speech.generateSpeech(text: text, voice: voice)
            } catch let SpeechGenerationError.rateLimited(retryAfter) where attempt < 2 {
                attempt += 1
                let seconds = min(15, max(1, retryAfter ?? pow(2, Double(attempt))))
                try await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    private func normalizedText(reads: [ReadItem]) -> String {
        DocumentAudioTextNormalizer.normalize(sections: reads.enumerated().map {
            fallbackOrdinal, read in
            DocumentAudioTextSection(
                title: read.title ?? "Section \(fallbackOrdinal + 1)",
                text: read.body,
                ordinal: read.sectionOrdinal ?? fallbackOrdinal)
        })
    }

    private func publish(_ metadata: DocumentAudioMetadata, documentID: String) {
        liveMetadata[documentID] = metadata
        do {
            try store?.upsertDocumentAudio(documentId: documentID, metadata: metadata)
        } catch {
            // The manifest remains authoritative and can rebuild this projection
            // on relaunch. Keep the UI honest about the SQLite write failure.
            liveMetadata[documentID]?.state = .failed(Self.userMessage(for: error))
        }
    }

    private func publishFailure(_ error: Error, documentID: String) {
        publish(DocumentAudioMetadata(
            state: .failed(Self.userMessage(for: error)),
            voice: voice.voice,
            model: voice.model,
            generationVersion: DocumentAudioManifest.currentGenerationVersion,
            updatedAt: Date()), documentID: documentID)
    }

    private static func userMessage(for error: Error) -> String {
        if let value = error as? SpeechGenerationError { return value.userMessage }
        if let value = error as? DocumentAudioAssetError { return value.userMessage }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == CocoaError.fileWriteOutOfSpace.rawValue {
            return "There is not enough free storage for the next audio part. Completed parts are safe."
        }
        return "Audio generation stopped. Completed parts are safe; choose Resume Audio to continue."
    }
}
