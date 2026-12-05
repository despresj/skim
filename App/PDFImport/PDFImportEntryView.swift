import SwiftUI
import UniformTypeIdentifiers

/// The one deliberate door into PDF import. It stays separate from the instant
/// clipboard path: importing a source is a conscious act because Skim will keep
/// the original and ask the reader to proof the conversion before reading it.
struct PDFImportEntryView: View {
    let onFile: (URL) -> Void
    let onLink: (URL) -> Void
    let onCancel: () -> Void

    @State private var choosingFile = false
    @State private var link = ""
    @State private var localError: String?
    @FocusState private var linkFocused: Bool
    @AccessibilityFocusState private var errorFocused: Bool

    var body: some View {
        ZStack {
            ReadingCanvas()

            ScrollView {
                VStack(spacing: 0) {
                    sourceMark
                    title
                        .padding(.top, 18)
                    explainer
                        .padding(.top, 12)

                    Button {
                        choosingFile = true
                    } label: {
                        Label("Choose from Files", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(PrimaryPillStyle())
                    .padding(.top, 34)
                    .accessibilityIdentifier("pdf-import.choose-file")

                    orDivider
                        .padding(.vertical, 22)

                    linkField

                    Button {
                        submitLink()
                    } label: {
                        Label("Import PDF link", systemImage: "link")
                    }
                    .buttonStyle(SecondaryPillStyle())
                    .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.48 : 1)
                    .padding(.top, 12)
                    .accessibilityIdentifier("pdf-import.submit-link")

                    privacyNote
                        .padding(.top, 30)

                    if let localError {
                        Text(localError)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.red)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("PDF import error: \(localError)")
                            .accessibilityFocused($errorFocused)
                            .padding(.top, 16)
                            .accessibilityIdentifier("pdf-import.entry-error")
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 76)
                .padding(.bottom, 36)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .overlay(alignment: .topLeading) {
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.readingMuted)
                    .frame(width: 44, height: 44)
                    .background(Color.readingSurface.opacity(0.72), in: Circle())
                    .overlay(Circle().stroke(Color.readingBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.leading, 16)
            .padding(.top, 8)
            .accessibilityLabel("Cancel PDF import")
            .accessibilityIdentifier("pdf-import.cancel")
        }
        .fileImporter(
            isPresented: $choosingFile,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                localError = nil
                onFile(url)
            case .failure(let error):
                localError = error.localizedDescription
            }
        }
        .onChange(of: localError) { _, newValue in
            guard newValue != nil else {
                errorFocused = false
                return
            }

            Task { @MainActor in
                await Task.yield()
                errorFocused = true
            }
        }
    }

    private var sourceMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color.readingSurface)
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(Color.readingBorder, lineWidth: 1)
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Color.readingAccent)
        }
        .frame(width: 68, height: 68)
        .accessibilityHidden(true)
    }

    private var title: some View {
        VStack(spacing: 8) {
            Text("SOURCE IMPORT")
                .font(.caption2.weight(.semibold))
                .tracking(3)
                .foregroundStyle(Color.readingMuted)
                .accessibilityHidden(true)
            Text("Bring the source with you.")
                .font(.title.bold())
                .fontDesign(.serif)
                .foregroundStyle(Color.readingForeground)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var explainer: some View {
        Text("Skim will find the reading thread, then place it beside the original so you can verify every line before it enters your library.")
            .font(.callout)
            .foregroundStyle(Color.readingMuted)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 440)
    }

    private var orDivider: some View {
        HStack(spacing: 14) {
            Rectangle().fill(Color.readingBorder).frame(height: 1)
            Text("OR")
                .font(.caption2.weight(.semibold))
                .tracking(2)
                .foregroundStyle(Color.readingMuted)
            Rectangle().fill(Color.readingBorder).frame(height: 1)
        }
    }

    private var linkField: some View {
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.readingMuted)
                .accessibilityHidden(true)
            TextField("https://example.com/document.pdf", text: $link)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .focused($linkFocused)
                .onSubmit(submitLink)
                .foregroundStyle(Color.readingForeground)
                .accessibilityIdentifier("pdf-import.link")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(linkFocused ? Color.readingAccent.opacity(0.7) : Color.readingBorder, lineWidth: 1))
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.readingAccent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Parsed on this device")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.readingForeground)
                Text("No OCR account, API key, upload, or per-page fee.")
                    .font(.caption)
                    .foregroundStyle(Color.readingMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .background(Color.readingSurface.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(Color.readingBorder, lineWidth: 1))
        .frame(maxWidth: 440)
    }

    private func submitLink() {
        let value = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value),
              url.scheme?.lowercased() == "https",
              url.host != nil
        else {
            localError = "Enter a complete HTTPS link to a PDF."
            return
        }
        localError = nil
        linkFocused = false
        onLink(url)
    }
}
