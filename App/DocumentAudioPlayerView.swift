import SwiftUI

struct DocumentAudioPlayerView: View {
    let player: DocumentAudioPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var scrubProgress = 0.0
    @State private var isScrubbing = false

    var body: some View {
        ZStack {
            ReadingCanvas()
            VStack(spacing: 28) {
                header
                Spacer(minLength: 10)

                Image(systemName: "waveform")
                    .font(.system(size: 68, weight: .light))
                    .foregroundStyle(Color.readingAccent)
                    .accessibilityHidden(true)

                VStack(spacing: 9) {
                    Text(player.title)
                        .font(.system(size: 24, weight: .bold, design: .serif))
                        .foregroundStyle(Color.readingForeground)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                    Text("AI-generated voice · saved on this device")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.readingMuted)
                }

                progress
                transport
                speed

                if case .failed(let message) = player.state {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.red)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: SkimLayout.compactColumnMaxWidth)
        }
        .presentationBackground { ReadingCanvas() }
        .interactiveDismissDisabled(false)
        .onChange(of: player.progress) { _, value in
            if !isScrubbing { scrubProgress = value }
        }
        .onAppear { scrubProgress = player.progress }
    }

    private var header: some View {
        HStack {
            Text("OFFLINE AUDIO")
                .font(.system(size: 12, weight: .semibold))
                .tracking(2.4)
                .foregroundStyle(Color.readingMuted)
            Spacer()
            Button {
                player.isPresented = false
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.readingForeground)
                    .frame(width: 44, height: 44)
                    .background(Color.readingSurface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close player")
        }
    }

    private var progress: some View {
        VStack(spacing: 6) {
            Slider(value: $scrubProgress, in: 0...1) { editing in
                isScrubbing = editing
                if !editing { player.seek(to: scrubProgress) }
            }
            .tint(Color.readingAccent)
            .accessibilityLabel("Audio position")
            .accessibilityValue("\(Int(scrubProgress * 100)) percent")

            HStack {
                Text(format(player.elapsed))
                Spacer()
                Text("−\(format(player.remaining))")
            }
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.readingMuted)
        }
    }

    private var transport: some View {
        HStack(spacing: 30) {
            Button { player.skip(seconds: -15) } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 27, weight: .medium))
            }
            .accessibilityLabel("Back 15 seconds")

            Button { player.togglePlayback() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .bold))
                    .frame(width: 76, height: 76)
                    .foregroundStyle(Color.readingBackground)
                    .background(Color.readingAccent, in: Circle())
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            Button { player.skip(seconds: 15) } label: {
                Image(systemName: "goforward.15")
                    .font(.system(size: 27, weight: .medium))
            }
            .accessibilityLabel("Forward 15 seconds")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.readingForeground)
    }

    private var speed: some View {
        HStack(spacing: 8) {
            Text("Speed")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.readingMuted)
            Spacer()
            ForEach([0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { rate in
                Button(label(rate)) { player.setRate(rate) }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(player.rate == rate
                        ? Color.readingBackground
                        : Color.readingForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(player.rate == rate
                        ? Color.readingAccent
                        : Color.readingSurface, in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityLabel("Playback speed \(label(rate))")
            }
        }
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        if total >= 3_600 {
            return String(format: "%d:%02d:%02d", total / 3_600, (total / 60) % 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func label(_ rate: Double) -> String {
        rate.rounded() == rate ? "\(Int(rate))×" : String(format: "%.2g×", rate)
    }
}
