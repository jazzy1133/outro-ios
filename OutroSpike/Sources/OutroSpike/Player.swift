import AVFoundation
import MediaPlayer
import Foundation

@MainActor
final class SpikePlayer: ObservableObject {
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var duration: Double = 20
    @Published var log: [String] = []
    @Published var downloadStatus = "Not started"
    @Published var downloadProgress: Double = 0

    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var timeObserver: Any?
    private var downloadTask: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?

    func addLog(_ message: String) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log.insert("[\(stamp)] \(message)", at: 0)
        if log.count > 60 { log.removeLast() }
    }

    func setup() {
        guard queuePlayer == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            try session.setActive(true)
            addLog("Audio session active: category=playback policy=longFormAudio route=\(session.currentRoute.outputs.first?.portName ?? "?")")
        } catch {
            addLog("Audio session FAILED: \(error.localizedDescription)")
        }

        guard let url = Bundle.main.url(forResource: "tone", withExtension: "wav") else {
            addLog("tone.wav NOT FOUND in bundle — resource copy failed")
            return
        }
        let item = AVPlayerItem(url: url)
        let player = AVQueuePlayer()
        looper = AVPlayerLooper(player: player, templateItem: item)
        queuePlayer = player
        addLog("Player ready with bundled tone.wav (20s loop)")

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.elapsed = time.seconds.isFinite ? time.seconds : 0
                self.isPlaying = (self.queuePlayer?.rate ?? 0) > 0
                self.updateNowPlaying()
            }
        }
        setupRemoteCommands()
        updateNowPlaying()
    }

    func togglePlay() {
        guard let player = queuePlayer else { setup(); return }
        if player.rate > 0 {
            player.pause()
            addLog("Paused")
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            addLog("Playing — now lock the phone / background the app to test")
        }
        isPlaying = player.rate > 0
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        queuePlayer?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        addLog("Seek to \(Int(seconds))s")
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "Outro Spike Tone",
            MPMediaItemPropertyArtist: "Phase 0 Test",
            MPMediaItemPropertyAlbumTitle: "LiveContainer Check",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.queuePlayer?.play(); self?.addLog("Remote: play") }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.queuePlayer?.pause(); self?.addLog("Remote: pause") }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlay(); self?.addLog("Remote: toggle") }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seek(to: 0); self?.addLog("Remote: next (restart)") }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.seek(to: 0); self?.addLog("Remote: previous (restart)") }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
        addLog("Remote commands registered (play/pause/toggle/next/prev/seek)")
    }

    /// Download-while-playing test: fetch a file over the network and save to Documents.
    /// Run it while audio plays with the screen locked to prove the process stays alive.
    func startDownloadTest() {
        guard downloadTask == nil else { return }
        guard let url = URL(string: "https://en.wikipedia.org/static/images/project-logos/enwiki.png") else { return }
        downloadStatus = "Downloading…"
        downloadProgress = 0
        addLog("Download test started (foreground URLSession)")
        let task = URLSession.shared.downloadTask(with: url) { [weak self] tempURL, response, error in
            Task { @MainActor in
                guard let self else { return }
                self.downloadTask = nil
                if let error {
                    self.downloadStatus = "FAILED: \(error.localizedDescription)"
                    self.addLog("Download FAILED: \(error.localizedDescription)")
                    return
                }
                guard let tempURL else {
                    self.downloadStatus = "FAILED: no file"
                    return
                }
                do {
                    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let dest = docs.appendingPathComponent("download-test.png")
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.moveItem(at: tempURL, to: dest)
                    let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int) ?? 0
                    self.downloadStatus = "Saved \(size) bytes to Documents"
                    self.downloadProgress = 1
                    self.addLog("Download OK: \(size) bytes saved to Documents/download-test.png")
                } catch {
                    self.downloadStatus = "Save FAILED: \(error.localizedDescription)"
                    self.addLog("Download save FAILED: \(error.localizedDescription)")
                }
            }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            Task { @MainActor in self?.downloadProgress = progress.fractionCompleted }
        }
        downloadTask = task
        task.resume()
    }
}
