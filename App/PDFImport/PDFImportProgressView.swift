import SwiftUI

/// Calm, truthful progress for work that may take minutes on a scan. The page
/// count is the status indicator; no indeterminate spinner pretending the app is
/// almost done, and no promise that iOS will finish after it is backgrounded.
struct PDFImportProgressView: View {
    let title: String
    let detail: String
    let fraction: Double?
    let pageLabel: String?
    let canCancel: Bool
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            ReadingCanvas()

            ScrollView {
                VStack(spacing: 0) {
                    progressGlyph

                    Text(title)
                        .font(.title.bold())
                        .fontDesign(.serif)
                        .foregroundStyle(Color.readingForeground)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 26)
                        .accessibilityAddTraits(.isHeader)

                    progressStatus

                    if canCancel {
                        Button("Cancel import", action: onCancel)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.readingMuted)
                            .padding(.horizontal, 20)
                            .frame(minHeight: 44)
                            .padding(.top, 30)
                            .accessibilityIdentifier("pdf-import.cancel-progress")
                    }
                }
                .padding(.horizontal, 34)
                .padding(.vertical, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var progressGlyph: some View {
        ZStack {
            Circle()
                .stroke(Color.readingBorder, lineWidth: 3)
            if let fraction {
                Circle()
                    .trim(from: 0, to: min(1, max(0, fraction)))
                    .stroke(
                        Color.readingAccent,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.25), value: fraction)
            } else {
                Circle()
                    .trim(from: 0.04, to: 0.27)
                    .stroke(
                        Color.readingAccent,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .symbolEffect(.pulse.byLayer, options: .repeating)
            }
            Image(systemName: "text.page")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.readingForeground)
        }
        .frame(width: 92, height: 92)
        .accessibilityHidden(true)
    }

    private var progressStatus: some View {
        VStack(spacing: 0) {
            Text(detail)
                .font(.body)
                .foregroundStyle(Color.readingMuted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            if let pageLabel {
                Text(pageLabel)
                    .font(.footnote.weight(.semibold))
                    .fontDesign(.monospaced)
                    .foregroundStyle(Color.readingAccent)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityStatus)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier(pageLabel == nil ? "pdf-import.status" : "pdf-import.page-progress")
    }

    private var accessibilityStatus: String {
        var components = [detail]

        if let pageLabel {
            components.append(pageLabel)
        } else if let fraction {
            components.append("\(Int((min(1, max(0, fraction)) * 100).rounded())) percent complete.")
        } else {
            components.append("In progress.")
        }

        return components.joined(separator: " ")
    }
}

struct PDFImportFailureView: View {
    let title: String
    let message: String
    let recovery: String?
    let retryLabel: String?
    let onRetry: () -> Void
    let onChooseAnother: () -> Void
    let onCancel: () -> Void

    @AccessibilityFocusState private var failureStatusFocused: Bool

    var body: some View {
        ZStack {
            ReadingCanvas()

            ScrollView {
                VStack(spacing: 0) {
                    failureStatus

                    if let recovery {
                        Text(recovery)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.readingForeground)
                            .multilineTextAlignment(.center)
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .background(Color.readingSurface.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
                            .overlay(RoundedRectangle(cornerRadius: 15)
                                .stroke(Color.readingBorder, lineWidth: 1))
                            .padding(.top, 22)
                    }

                    if let retryLabel {
                        Button(retryLabel, action: onRetry)
                            .buttonStyle(PrimaryPillStyle())
                            .padding(.top, 26)
                            .accessibilityIdentifier("pdf-import.retry")
                    }

                    Button("Choose another PDF", action: onChooseAnother)
                        .buttonStyle(SecondaryPillStyle())
                        .padding(.top, 12)
                        .accessibilityIdentifier("pdf-import.choose-another")

                    Button("Close", action: onCancel)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.readingMuted)
                        .frame(minHeight: 44)
                        .padding(.top, 14)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityIdentifier("pdf-import.failure")
        .task {
            await Task.yield()
            failureStatusFocused = true
        }
    }

    private var failureStatus: some View {
        VStack(spacing: 0) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.title.weight(.medium))
                .foregroundStyle(Color.readingAccent)
                .frame(width: 82, height: 82)
                .background(Color.readingSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.readingBorder, lineWidth: 1))

            Text(title)
                .font(.title.bold())
                .fontDesign(.serif)
                .foregroundStyle(Color.readingForeground)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 24)

            Text(message)
                .font(.body)
                .foregroundStyle(Color.readingMuted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(message)")
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($failureStatusFocused)
    }
}
