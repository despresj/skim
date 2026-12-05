@preconcurrency import PDFKit
import SwiftUI

/// Reader-facing source inspection. It opens as a compact crop so checking a
/// questionable word is quick, then expands in-place to the complete native PDF
/// page when surrounding layout matters.
struct ReaderSourceLensView: View {
    private enum SourceAccessState: Equatable {
        case checking
        case unlocked
        case locked
        case unavailable
    }

    let context: ReaderPDFSourceContext
    let viewModel: ReaderViewModel
    let onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showsFullPage = false
    @State private var pageIndex: Int
    @State private var flagResult: PDFSourceFlagResult?
    @State private var accessState: SourceAccessState = .checking
    @State private var password = ""
    @State private var viewingPassword: String?
    @State private var passwordError: String?
    @FocusState private var passwordFocused: Bool
    private let highlights: [PDFSourceHighlight]

    init(
        context: ReaderPDFSourceContext,
        viewModel: ReaderViewModel,
        onDismiss: @escaping () -> Void
    ) {
        self.context = context
        self.viewModel = viewModel
        self.onDismiss = onDismiss
        _pageIndex = State(initialValue: context.pageIndex)
        highlights = context.highlights.map {
            PDFSourceHighlight(
                pageIndex: context.pageIndex,
                bounds: $0,
                style: .primary)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if accessState == .checking {
                    ProgressView("Opening source…")
                        .tint(Color.readingAccent)
                        .foregroundStyle(Color.readingMuted)
                } else if accessState == .locked {
                    passwordGate
                } else if accessState == .unavailable {
                    ContentUnavailableView(
                        "Source unavailable",
                        systemImage: "doc.badge.ellipsis",
                        description: Text("The retained PDF could not be opened."))
                } else if showsFullPage {
                    fullPage
                } else {
                    compactLens
                }
            }
            .background(ReadingCanvas())
            .navigationTitle(showsFullPage ? "PDF source" : "Source Lens")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onDismiss)
                }
                if showsFullPage {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsFullPage = false
                            pageIndex = context.pageIndex
                        } label: {
                            Label("Show matched passage", systemImage: "scope")
                        }
                    }
                }
            }
        }
        .presentationDetents(showsFullPage ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .task(id: context.sourceURL) { inspectSourceAccess() }
    }

    private var compactLens: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PDFSourceLensCard(
                    url: context.sourceURL,
                    pageIndex: context.pageIndex,
                    region: context.region,
                    password: viewingPassword,
                    highlights: context.highlights,
                    matchLabel: context.matchLabel,
                    isFlagged: isFlagged,
                    onExpand: {
                        pageIndex = context.pageIndex
                        showsFullPage = true
                    },
                    onFlag: flagIssue)

                compactActions

                flagFeedbackView
            }
            .padding(20)
        }
    }

    private var fullPage: some View {
        VStack(spacing: 0) {
            PDFSourceViewer(
                url: context.sourceURL,
                pageIndex: $pageIndex,
                password: viewingPassword,
                highlights: highlights,
                focusedHighlightID: pageIndex == context.pageIndex ? highlights.first?.id : nil,
                accessibilityIdentifier: "reader.pdf-source.full-page")

            VStack(spacing: 9) {
                if pageIndex != context.pageIndex {
                    Label(
                        "Viewing page \(pageIndex + 1). Actions stay with the matched passage on page \(context.pageIndex + 1).",
                        systemImage: "pin.fill"
                    )
                    .font(.footnote)
                    .foregroundStyle(Color.readingMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("pdf.source-lens.browsing-note")
                }

                fullPageActions
                flagFeedbackView
            }
            .padding(16)
            .background(Color.readingSurface)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.readingBorder).frame(height: 1)
            }
        }
    }

    private func flagIssue() {
        guard !isFlagged else { return }
        let result = viewModel.flagPDFSource(context)
        withAnimation(.easeOut(duration: 0.18)) { flagResult = result }
    }

    private func readMatchedPassage() {
        viewModel.readFromPDFSource(context)
        onDismiss()
    }

    private var compactActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                readMatchedButton
                showFullPageButton
            }
            VStack(spacing: 10) {
                readMatchedButton
                showFullPageButton
            }
        }
    }

    private var readMatchedButton: some View {
        Button(action: readMatchedPassage) {
            Label("Read matched passage", systemImage: "play.fill")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(PrimaryPillStyle())
        .accessibilityHint("Returns the reader to the highlighted passage, even after browsing other PDF pages")
        .accessibilityIdentifier("pdf.source-lens.read-from-here")
    }

    private var showFullPageButton: some View {
        Button {
            pageIndex = context.pageIndex
            showsFullPage = true
        } label: {
            Label("Show full page", systemImage: "arrow.up.left.and.arrow.down.right")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(SecondaryPillStyle())
    }

    private var fullPageActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                flagMatchedButton
                readMatchedButton
            }
            VStack(spacing: 10) {
                flagMatchedButton
                readMatchedButton
            }
        }
    }

    private var flagMatchedButton: some View {
        Button(action: flagIssue) {
            Label(flagButtonLabel,
                  systemImage: isFlagged ? "flag.fill" : "flag")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(SecondaryPillStyle())
        .disabled(isFlagged)
        .accessibilityHint("Flags the highlighted reading passage, not the currently viewed PDF page")
    }

    private var isFlagged: Bool {
        flagResult == .inserted || flagResult == .alreadyFlagged
    }

    private var flagButtonLabel: String {
        switch flagResult {
        case .inserted: "Matched passage flagged"
        case .alreadyFlagged: "Passage already flagged"
        case .failed, nil: "Flag matched passage"
        }
    }

    private var flagFeedback: (
        message: String,
        systemImage: String,
        color: Color,
        accessibilityIdentifier: String
    )? {
        switch flagResult {
        case .inserted:
            return (
                "Flagged for your next Proof review",
                "flag.fill",
                Color.readingAccent,
                "pdf.source-lens.flagged")
        case .alreadyFlagged:
            return (
                "This passage was already flagged for Proof review",
                "info.circle.fill",
                Color.readingMuted,
                "pdf.source-lens.already-flagged")
        case .failed:
            return (
                "The flag wasn’t saved. Try again.",
                "exclamationmark.triangle.fill",
                Color.red.opacity(0.82),
                "pdf.source-lens.flag-failed")
        case nil:
            return nil
        }
    }

    @ViewBuilder
    private var flagFeedbackView: some View {
        if let flagFeedback {
            Label(flagFeedback.message, systemImage: flagFeedback.systemImage)
                .font(.footnote.weight(.medium))
                .foregroundStyle(flagFeedback.color)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
                .transition(.opacity)
                .accessibilityIdentifier(flagFeedback.accessibilityIdentifier)
        }
    }

    private var passwordGate: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "lock.doc")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(Color.readingAccent)

                Text("Unlock the original")
                    .font(.title.bold())
                    .fontDesign(.serif)
                    .foregroundStyle(Color.readingForeground)

                Text("The parsed reading is already available. Enter the PDF password only when you want to inspect its retained source.")
                    .font(.body)
                    .foregroundStyle(Color.readingMuted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)

                SecureField("PDF password", text: $password)
                    .textContentType(.password)
                    .focused($passwordFocused)
                    .submitLabel(.continue)
                    .onSubmit(unlockSource)
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .foregroundStyle(Color.readingForeground)
                    .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(passwordFocused ? Color.readingAccent.opacity(0.7) : Color.readingBorder,
                                lineWidth: 1))
                    .accessibilityIdentifier("pdf.source-lens.password")

                if let passwordError {
                    Text(passwordError)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.red)
                        .multilineTextAlignment(.center)
                }

                Button("Unlock locally", action: unlockSource)
                    .buttonStyle(PrimaryPillStyle())
                    .disabled(password.isEmpty)
                    .opacity(password.isEmpty ? 0.45 : 1)

                Text("The password remains in memory only for this Source Lens and is never saved.")
                    .font(.caption)
                    .foregroundStyle(Color.readingMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaPadding(.vertical, dynamicTypeSize.isAccessibilitySize ? 12 : 0)
        .onAppear { passwordFocused = true }
    }

    private func inspectSourceAccess() {
        guard let document = PDFDocument(url: context.sourceURL) else {
            accessState = .unavailable
            return
        }
        accessState = document.isLocked ? .locked : .unlocked
    }

    private func unlockSource() {
        // A PDF password can intentionally begin or end with whitespace.
        let candidate = password
        guard !candidate.isEmpty,
              let document = PDFDocument(url: context.sourceURL),
              document.unlock(withPassword: candidate),
              !document.isLocked else {
            passwordError = "That password didn’t unlock this PDF."
            return
        }
        viewingPassword = candidate
        password = ""
        passwordError = nil
        passwordFocused = false
        accessState = .unlocked
    }
}
