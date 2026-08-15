import SwiftUI

/// BYOK key management. The key lives in Keychain; this screen only ever shows a
/// mask. Copy is explicit that enabling checks may upload read text on paste.
struct AIFeaturesView: View {
    let service: ComprehensionService
    let settings: AISettings
    @Environment(\.dismiss) private var dismiss

    @State private var draftKey = ""
    @State private var status: String?
    @State private var testing = false
    @State private var showingConsent = false
    @State private var cachedVoiceBytes = 0
    @State private var clearingVoiceCache = false

    var body: some View {
        ZStack {
            ReadingCanvas()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("AI Features")
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(Color.readingForeground)

                    Text("Use your own OpenAI API key for optional comprehension questions "
                        + "and read-aloud narration. Your key is stored locally in iOS Keychain. "
                        + "Skim does not provide API credits. When AI comprehension checks are "
                        + "enabled, eligible pasted/imported reads may be sent to OpenAI in the "
                        + "background so questions are ready when you finish. Read aloud sends "
                        + "text in narration chunks only after you choose it from the reader menu.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.readingMuted)

                    Toggle("Enable comprehension checks", isOn: Binding(
                        get: { settings.enabled },
                        set: { turnedOn in
                            if turnedOn {
                                // Enabling is the consent moment: once accepted, every
                                // eligible paste pre-generates in the background (text may
                                // be sent to OpenAI on paste). Stay off until they accept.
                                if settings.consentAccepted { settings.enabled = true }
                                else { showingConsent = true }
                            } else {
                                settings.enabled = false
                            }
                        }))
                        .tint(Color.readingAccent)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.readingForeground)
                        .sheet(isPresented: $showingConsent) {
                            ComprehensionConsentView(
                                onContinue: {
                                    settings.consentAccepted = true
                                    settings.enabled = true
                                    showingConsent = false
                                },
                                onCancel: { showingConsent = false })
                        }

                    if let masked = service.maskedKey() {
                        HStack {
                            Text(masked).font(.system(size: 15, design: .monospaced))
                                .foregroundStyle(Color.readingForeground)
                            Spacer()
                            Button("Delete", role: .destructive) {
                                try? service.deleteKey(); status = "Key deleted."
                            }
                        }
                    } else {
                        SecureField("sk-…", text: $draftKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 15, design: .monospaced))
                        HStack(spacing: 12) {
                            Button("Save key") {
                                guard !draftKey.isEmpty else { return }
                                try? service.saveKey(draftKey); draftKey = ""; status = "Key saved."
                            }.buttonStyle(PrimaryPillStyle())
                            Button(testing ? "Testing…" : "Test key") { Task { await test() } }
                                .buttonStyle(SecondaryPillStyle())
                                .disabled(testing || draftKey.isEmpty)
                        }
                    }

                    if service.hasKey {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.readingAccent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Read aloud is ready")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.readingForeground)
                                Text("Pause on a read, open the ••• menu, and choose Read aloud. The highlighted word follows the AI-generated voice.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.readingMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(14)
                        .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.readingBorder, lineWidth: 1))
                    }

                    voiceCacheRow

                    if let status { Text(status).font(.system(size: 13))
                        .foregroundStyle(Color.readingMuted) }
                    Spacer(minLength: 0)
                }
                .padding(22)
                .frame(maxWidth: SkimLayout.compactColumnMaxWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .presentationBackground { ReadingCanvas() }
        .task { cachedVoiceBytes = await ReadAloudCache.shared.usageBytes() }
    }

    private var voiceCacheRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Voice cache")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.readingForeground)
                Text(cachedVoiceBytes == 0
                     ? "No saved narration"
                     : "\(ByteCountFormatter.string(fromByteCount: Int64(cachedVoiceBytes), countStyle: .file)) saved locally")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.readingMuted)
            }
            Spacer(minLength: 12)
            Button(clearingVoiceCache ? "Clearing…" : "Clear") {
                Task {
                    clearingVoiceCache = true
                    await ReadAloudCache.shared.clear()
                    cachedVoiceBytes = await ReadAloudCache.shared.usageBytes()
                    clearingVoiceCache = false
                    status = "Voice cache cleared."
                }
            }
            .buttonStyle(SecondaryPillStyle())
            .disabled(cachedVoiceBytes == 0 || clearingVoiceCache)
        }
        .padding(14)
        .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(Color.readingBorder, lineWidth: 1))
    }

    /// Saves the draft key first (Test validates the configured model + request path).
    private func test() async {
        testing = true; defer { testing = false }
        if service.maskedKey() == nil, !draftKey.isEmpty { try? service.saveKey(draftKey) }
        switch await service.testKey() {
        case .success: status = "Key works."; draftKey = ""
        case .failure(let e): status = e.userMessage
        }
    }
}
