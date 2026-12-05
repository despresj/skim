import AVFoundation
import Foundation
import MediaPlayer
import Observation

@MainActor
@Observable
final class DocumentAudioPlayer {
    enum State: Equatable {
        case idle
        case loading
        case ready
        case playing
        case paused
        case finished
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var documentID: String?
    private(set) var title = ""
    private(set) var elapsed: Double = 0
    private(set) var duration: Double = 0
    private(set) var rate: Double = 1
    var isPresented = false

    @ObservationIgnored private var player: AVQueuePlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var completionObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var remoteTargets: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var chunkURLs: [URL] = []
    @ObservationIgnored private var chunkDurations: [Double] = []

    private static let rates: [Double] = [0.75, 1, 1.25, 1.5, 1.75, 2]

    init() {
        configureRemoteCommands()
    }

    var isLoaded: Bool { documentID != nil && player != nil }
    var isPlaying: Bool { state == .playing }
    var remaining: Double { max(0, duration - elapsed) }
    var progress: Double { duration > 0 ? min(1, max(0, elapsed / duration)) : 0 }
    var rateLabel: String {
        rate.rounded() == rate ? "\(Int(rate))×" : String(format: "%.2g×", rate)
    }

    func load(documentID: String, title: String, track: DocumentAudioOfflineTrack) throws {
        stop(clearPresentation: false)
        guard track.manifest.isComplete,
              track.chunkURLs.count == track.manifest.chunks.count,
              !track.chunkURLs.isEmpty else {
            throw DocumentAudioAssetError.missingManifest
        }
        self.documentID = documentID
        self.title = title
        chunkURLs = track.chunkURLs
        chunkDurations = track.manifest.chunks
            .sorted(by: { $0.index < $1.index })
            .map(\.duration)
        duration = chunkDurations.reduce(0, +)
        elapsed = 0
        try configureAudioSession()
        mountQueue(startingAt: 0, localTime: 0, shouldPlay: false)
        state = .ready
        isPresented = true
        updateNowPlaying()
    }

    func togglePlayback() {
        switch state {
        case .playing:
            pause()
        case .ready, .paused:
            play()
        case .finished:
            seek(to: 0, shouldPlay: true)
        case .idle, .loading, .failed:
            break
        }
    }

    func play() {
        guard let player, isLoaded else { return }
        do { try configureAudioSession() } catch {
            state = .failed("Skim could not open the audio playback route.")
            return
        }
        player.defaultRate = Float(rate)
        player.playImmediately(atRate: Float(rate))
        state = .playing
        updateNowPlaying()
    }

    func pause() {
        guard let player else { return }
        player.pause()
        state = .paused
        updateElapsed()
        updateNowPlaying()
    }

    func skip(seconds: Double) {
        seek(to: elapsed + seconds, shouldPlay: isPlaying)
    }

    func seek(to fraction: Double) {
        seek(to: duration * min(1, max(0, fraction)), shouldPlay: isPlaying)
    }

    func setRate(_ value: Double) {
        guard let closest = Self.rates.min(by: { abs($0 - value) < abs($1 - value) }) else { return }
        rate = closest
        player?.defaultRate = Float(closest)
        if isPlaying { player?.rate = Float(closest) }
        updateNowPlaying()
    }

    func stop(clearPresentation: Bool = true) {
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        completionObservers.forEach(NotificationCenter.default.removeObserver)
        completionObservers.removeAll()
        player?.pause()
        player?.removeAllItems()
        player = nil
        documentID = nil
        title = ""
        elapsed = 0
        duration = 0
        chunkURLs = []
        chunkDurations = []
        state = .idle
        if clearPresentation { isPresented = false }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        updateRemoteCommandAvailability()
        try? AVAudioSession.sharedInstance().setActive(
            false, options: [.notifyOthersOnDeactivation])
    }

    func fail(title: String, message: String) {
        self.title = title
        state = .failed(message)
        isPresented = true
        updateNowPlaying()
    }

    private func seek(to target: Double, shouldPlay: Bool) {
        guard !chunkURLs.isEmpty, duration > 0 else { return }
        let clamped = min(duration, max(0, target))
        var prefix: Double = 0
        var targetIndex = chunkDurations.count - 1
        for index in chunkDurations.indices {
            if clamped < prefix + chunkDurations[index] || index == chunkDurations.count - 1 {
                targetIndex = index
                break
            }
            prefix += chunkDurations[index]
        }
        let local = min(chunkDurations[targetIndex], max(0, clamped - prefix))
        mountQueue(startingAt: targetIndex, localTime: local, shouldPlay: shouldPlay)
        elapsed = clamped
        state = shouldPlay ? .playing : .paused
        updateNowPlaying()
    }

    private func mountQueue(startingAt index: Int, localTime: Double, shouldPlay: Bool) {
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        completionObservers.forEach(NotificationCenter.default.removeObserver)
        completionObservers.removeAll()

        let items = chunkURLs[index...].map(AVPlayerItem.init(url:))
        let queue = AVQueuePlayer(items: items)
        queue.actionAtItemEnd = .advance
        queue.defaultRate = Float(rate)
        player = queue
        timeObserver = queue.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateElapsed()
            }
        }
        for (offset, item) in items.enumerated() {
            let absoluteIndex = index + offset
            completionObservers.append(NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.itemFinished(index: absoluteIndex)
                }
            })
        }
        queue.seek(
            to: CMTime(seconds: localTime, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero)
        if shouldPlay { queue.playImmediately(atRate: Float(rate)) }
        updateRemoteCommandAvailability()
    }

    private func itemFinished(index: Int) {
        if index == chunkURLs.count - 1 {
            elapsed = duration
            state = .finished
            player?.pause()
        }
        updateNowPlaying()
    }

    private func updateElapsed() {
        guard let player,
              let item = player.currentItem,
              let url = (item.asset as? AVURLAsset)?.url,
              let index = chunkURLs.firstIndex(of: url) else { return }
        let prefix = chunkDurations.prefix(index).reduce(0, +)
        let local = item.currentTime().seconds
        if local.isFinite { elapsed = min(duration, max(0, prefix + local)) }
        if state == .playing, player.timeControlStatus == .paused,
           elapsed + 0.25 < duration {
            state = .paused
        }
        updateNowPlaying()
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
    }

    private func configureRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        remoteTargets.append((commands.playCommand, commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.play() }
            return .success
        }))
        remoteTargets.append((commands.pauseCommand, commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }))
        remoteTargets.append((commands.togglePlayPauseCommand,
                              commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.togglePlayback() }
            return .success
        }))
        commands.skipForwardCommand.preferredIntervals = [15]
        remoteTargets.append((commands.skipForwardCommand,
                              commands.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.skip(seconds: 15) }
            return .success
        }))
        commands.skipBackwardCommand.preferredIntervals = [15]
        remoteTargets.append((commands.skipBackwardCommand,
                              commands.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.skip(seconds: -15) }
            return .success
        }))
        remoteTargets.append((commands.changePlaybackPositionCommand,
                              commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.seek(to: event.positionTime, shouldPlay: self.isPlaying)
            }
            return .success
        }))
        updateRemoteCommandAvailability()
    }

    private func updateRemoteCommandAvailability() {
        let commands = MPRemoteCommandCenter.shared()
        let loaded = isLoaded
        commands.playCommand.isEnabled = loaded && !isPlaying
        commands.pauseCommand.isEnabled = loaded && isPlaying
        commands.togglePlayPauseCommand.isEnabled = loaded
        commands.skipForwardCommand.isEnabled = loaded
        commands.skipBackwardCommand.isEnabled = loaded
        commands.changePlaybackPositionCommand.isEnabled = loaded
    }

    private func updateNowPlaying() {
        guard isLoaded else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: "Skim · AI-generated voice",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: rate,
        ]
        updateRemoteCommandAvailability()
    }
}
