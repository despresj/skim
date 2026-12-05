import SwiftUI

/// The calm landing for a `skim://read?url=…` deep link. Direct PDF links can now
/// enter the source-proofing flow; ordinary webpages remain honest fallbacks
/// rather than being mistaken for readable documents.
struct LinkFallbackView: View {
    let viewModel: ReaderViewModel
    let pdfImporter: PDFImportCoordinator
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            ReadingCanvas()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(spacing: 14) {
                    Text("Link received")
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(Color.readingForeground)

                    Text(viewModel.pendingLink ?? "")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Color.readingMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .background(Color.readingSurface,
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.readingBorder, lineWidth: 1)
                        )

                    Text(isLikelyPDF
                         ? "This looks like a PDF source."
                         : canTryPDFImport
                            ? "Skim can check whether this secure link points to a PDF."
                            : "Article extraction coming soon.")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Color.readingMuted)
                }

                Spacer(minLength: 24)
                Spacer(minLength: 24)

                actions
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: SkimLayout.compactColumnMaxWidth)
            .frame(maxWidth: .infinity)
        }
    }

    /// Thumb-range actions: open the link (primary), copy it (quiet), or back
    /// out to the paste screen. Kept low on the surface, within reach.
    private var actions: some View {
        VStack(spacing: 12) {
            if isLikelyPDF {
                Button("Import PDF", action: importPendingPDF)
                .buttonStyle(PrimaryPillStyle())
                .accessibilityIdentifier("link.import-pdf")
            }

            if isLikelyPDF {
                Button("Open instead", action: openPendingLink)
                    .buttonStyle(SecondaryPillStyle())
            } else {
                Button("Open link", action: openPendingLink)
                    .buttonStyle(PrimaryPillStyle())
                if canTryPDFImport {
                    Button("Try as PDF", action: importPendingPDF)
                        .buttonStyle(SecondaryPillStyle())
                        .accessibilityHint("Skim will verify the downloaded file before importing it")
                        .accessibilityIdentifier("link.try-pdf")
                }
            }

            Button("Copy link") {
                viewModel.copyLink()
            }
            .buttonStyle(SecondaryPillStyle())

            Button("Not now") {
                viewModel.dismissLink()
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Color.readingMuted)
            .buttonStyle(.plain)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private var isLikelyPDF: Bool {
        guard let link = viewModel.pendingLink,
              let url = URL(string: link),
              url.scheme?.lowercased() == "https" else { return false }
        return url.pathExtension.caseInsensitiveCompare("pdf") == .orderedSame
            || url.absoluteString.lowercased().contains(".pdf?")
    }

    private var canTryPDFImport: Bool {
        guard let link = viewModel.pendingLink,
              let url = URL(string: link) else { return false }
        return url.scheme?.lowercased() == "https" && url.host != nil
    }

    private func importPendingPDF() {
        guard let link = viewModel.pendingLink, let url = URL(string: link) else { return }
        viewModel.dismissLink()
        viewModel.overlayPresented()
        pdfImporter.importLink(url)
    }

    private func openPendingLink() {
        if let link = viewModel.pendingLink, let url = URL(string: link) {
            openURL(url)
        }
        viewModel.dismissLink()
    }
}
