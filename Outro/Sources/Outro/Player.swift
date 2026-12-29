import Foundation
import Combine
import AVFoundation
import MediaPlayer
import UIKit

enum RepeatMode: Int, Codable { case off, all, one }

@MainActor
final class AppState: ObservableObject {
    @Published var client: SubsonicClient?
    @Published var credentials: Credentials?
    let player = PlayerEngine()
    private var cancellable: AnyCancellable?

    init() {
        // Views observe AppState; forward player changes so UI stays live.
        cancellable = player.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if let creds = Keychain.load() {
            credentials = creds
            client = SubsonicClient(credentials: creds)
            player.attach(client: client)
            DownloadManager.shared.attach(client: client)
            player.restoreQueue()
        }
    }
    func login(_ creds: Credentials) {
        Keychain.save(creds)
        credentials = creds
        client = SubsonicClient(credentials: creds)
        player.attach(client: client)
        DownloadManager.shared.attach(client: client)
    }
    func logout() {
        player.stopAndClear()
        Keychain.clear()
        credentials = nil
        client = nil
    }
}

@MainActor
final class PlayerEngine: ObservableObject {
    @Published var queue: [Song] = []
    @Published var index: Int = -1
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var duration: Double = 0
    @Published var shuffleOn = false
    @Published var repeatMode: RepeatMode = .off
    @Published var speed: Float = {
        let saved = UserDefaults.standard.float(forKey: "playbackSpeed")
        return saved > 0 ? saved : 1.0
    }()
    @Published var isBuffering = false
    @Published var errorMessage: String?
    @Published var sleepMinutes: Int = 0          // 0 = off
    @Published var sleepAtTrackEnd = false
    private var sleepTask: Task<Void, Never>?
    private var autoDownloadTask: Task<Void, Never>?
    private var fadeTask: Task<Void, Never>?
    private var crossfadeArmedFor: String?

    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
    var nextSong: Song? {
        if queue.indices.contains(index + 1) { return queue[index + 1] }
        if repeatMode == .all, queue.count > 1 { return queue.first }
        return nil
    }
    var upcoming: [Song] {
        index + 1 < queue.count ? Array(queue[(index + 1)...]) : []
    }
    var upcomingDuration: Double { upcoming.reduce(0) { $0 + $1.durationSeconds } }
    var maxBitrate: Int {
        get { UserDefaults.standard.integer(forKey: "maxBitrate") }
        set { UserDefaults.standard.set(newValue, forKey: "maxBitrate") }
    }
    var scrobbling: Bool {
        get { UserDefaults.standard.object(forKey: "scrobbling") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "scrobbling") }
    }

    private var client: SubsonicClient?
    private let avPlayer = AVQueuePlayer()
    private var itemSong: [ObjectIdentifier: String] = [:]
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var scrobbledCurrent = false
    private var nowPlayingArtwork: MPMediaItemArtwork?
    private var sessionConfigured = false

    func attach(client: SubsonicClient?) { self.client = client }

    // MARK: Session / remote

    private func configureSessionIfNeeded() {
        guard !sessionConfigured else { return }
        sessionConfigured = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
        try? session.setActive(true)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        timeObserver = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            Task { @MainActor in self?.tick(time) }
        }
        rateObservation = avPlayer.observe(\.rate, options: [.new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = player.rate > 0
                self.updateNowPlaying()
            }
        }
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.itemEnded(note.object as? AVPlayerItem) }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.handleInterruption(note) }
        }
        setupRemoteCommands()
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .ended,
           let optsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
           AVAudioSession.InterruptionOptions(rawValue: optsRaw).contains(.shouldResume) {
            resume()
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }; return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }; return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }; return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }; return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }; return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }
            return .success
        }
        center.changePlaybackRateCommand.supportedPlaybackRates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
        center.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.setSpeed(e.playbackRate) }
            return .success
        }
    }

    // MARK: Queue control

    func play(songs: [Song], startAt: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        configureSessionIfNeeded()
        var list = songs
        var start = min(max(startAt, 0), songs.count - 1)
        shuffleOn = shuffled
        if shuffled {
            let first = list.remove(at: start)
            list.shuffle()
            list.insert(first, at: 0)
            start = 0
        }
        queue = list
        index = start
        loadCurrent(autoplay: true)
    }

    func playNext(_ song: Song) {
        if queue.isEmpty { play(songs: [song]); return }
        // No duplicates in Playing Next: move an existing upcoming copy.
        if index + 1 < queue.count,
           let existing = queue[(index + 1)...].firstIndex(where: { $0.id == song.id }) {
            queue.remove(at: existing)
        }
        queue.insert(song, at: min(index + 1, queue.count))
        rebuildUpcoming()
        persistQueue()
    }
    func clearUpcoming() {
        guard index + 1 < queue.count else { return }
        queue = Array(queue[...index])
        rebuildUpcoming()
        persistQueue()
    }
    func removeUpcoming(at offsets: IndexSet) {
        // Offsets are relative to the upcoming slice.
        let absolute = IndexSet(offsets.map { $0 + index + 1 })
        removeFromQueue(at: absolute)
    }
    func moveUpcoming(from source: IndexSet, to destination: Int) {
        let absSource = IndexSet(source.map { $0 + index + 1 })
        moveInQueue(from: absSource, to: destination + index + 1)
    }
    func addToQueue(_ song: Song) {
        if queue.isEmpty { play(songs: [song]); return }
        queue.append(song)
        rebuildUpcoming()
        persistQueue()
    }
    func removeFromQueue(at offsets: IndexSet) {
        let removingCurrent = offsets.contains(index)
        let removedBefore = offsets.filter { $0 < index }.count
        for i in offsets.sorted(by: >) where queue.indices.contains(i) { queue.remove(at: i) }
        index -= removedBefore
        if queue.isEmpty { stopAndClear(); return }
        if removingCurrent {
            index = min(index, queue.count - 1)
            loadCurrent(autoplay: isPlaying)
        } else {
            rebuildUpcoming()
        }
        persistQueue()
    }
    func moveInQueue(from source: IndexSet, to destination: Int) {
        let currentId = current?.id
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentId, let i = queue.firstIndex(where: { $0.id == currentId }) { index = i }
        rebuildUpcoming()
        persistQueue()
    }
    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        loadCurrent(autoplay: true)
    }

    func toggle() { isPlaying ? pause() : resume() }
    func resume() {
        configureSessionIfNeeded()
        try? AVAudioSession.sharedInstance().setActive(true)
        if avPlayer.currentItem == nil, current != nil { loadCurrent(autoplay: true); return }
        avPlayer.rate = speed
        isPlaying = true
        updateNowPlaying()
    }
    func pause() {
        avPlayer.pause()
        isPlaying = false
        updateNowPlaying()
        persistQueue()
    }
    func next() {
        if repeatMode == .one { seek(to: 0); resume(); return }
        guard index + 1 < queue.count else {
            if repeatMode == .all, !queue.isEmpty { jump(to: 0) }
            return
        }
        if avPlayer.items().count > 1 {
            index += 1
            avPlayer.advanceToNextItem()
            onTrackChanged()
        } else {
            jump(to: index + 1)
        }
    }
    func previous() {
        if elapsed > 3 { seek(to: 0); return }
        guard index > 0 else { seek(to: 0); return }
        jump(to: index - 1)
    }
    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        avPlayer.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                      toleranceBefore: .zero, toleranceAfter: .zero)
        elapsed = target
        updateNowPlaying()
    }
    func setSpeed(_ rate: Float) {
        speed = rate
        UserDefaults.standard.set(rate, forKey: "playbackSpeed")
        if isPlaying { avPlayer.rate = rate }
        updateNowPlaying()
    }
    func toggleShuffle() {
        shuffleOn.toggle()
        guard current != nil else { return }
        if shuffleOn {
            // keep played history, shuffle only upcoming
            var upcoming = Array(queue.suffix(from: index + 1))
            upcoming.shuffle()
            queue = Array(queue.prefix(index + 1)) + upcoming
        }
        rebuildUpcoming()
        persistQueue()
    }
    func cycleRepeat() {
        repeatMode = RepeatMode(rawValue: (repeatMode.rawValue + 1) % 3) ?? .off
        rebuildUpcoming()
    }

    func toggleStarCurrent() {
        guard let song = current else { return }
        let newValue = !song.isStarred
        queue[index].starred = newValue ? ISO8601DateFormatter().string(from: Date()) : nil
        Task { try? await client?.setStarred(id: song.id, starred: newValue) }
    }

    func stopAndClear() {
        avPlayer.pause()
        avPlayer.removeAllItems()
        queue = []; index = -1; elapsed = 0; duration = 0; isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        UserDefaults.standard.removeObject(forKey: "savedQueue")
    }

    // MARK: Item management

    private func makeItem(_ song: Song) -> AVPlayerItem? {
        if let local = DownloadManager.shared.localURL(for: song.id) {
            let item = AVPlayerItem(url: local)
            itemSong[ObjectIdentifier(item)] = song.id
            EQTap.attach(to: item, preset: AppSettings.shared.eqPreset)
            return item
        }
        if AppSettings.shared.offlineMode {
            if song.id == current?.id {
                errorMessage = "\(song.title) isn't downloaded. Turn off Offline mode in Settings to stream it."
            }
            return nil
        }
        guard let client, let url = client.streamURL(songId: song.id, maxBitrate: maxBitrate)
        else { return nil }
        let item = AVPlayerItem(url: url)
        itemSong[ObjectIdentifier(item)] = song.id
        EQTap.attach(to: item, preset: AppSettings.shared.eqPreset)
        return item
    }

    private func loadCurrent(autoplay: Bool) {
        guard let song = current else { return }
        configureSessionIfNeeded()
        avPlayer.removeAllItems()
        itemSong.removeAll()
        guard let item = makeItem(song) else {
            errorMessage = "Couldn't build a stream URL for this song."
            return
        }
        avPlayer.insert(item, after: nil)
        enqueueNext()
        elapsed = 0
        duration = song.durationSeconds
        scrobbledCurrent = false
        observeStatus(item)
        if autoplay {
            try? AVAudioSession.sharedInstance().setActive(true)
            avPlayer.rate = speed
            isPlaying = true
        }
        onTrackChanged()
    }

    private func enqueueNext() {
        let nextIndex = index + 1
        if queue.indices.contains(nextIndex), let item = makeItem(queue[nextIndex]) {
            avPlayer.insert(item, after: avPlayer.items().last)
        } else if repeatMode == .all, let first = queue.first, queue.count > 1,
                  let item = makeItem(first) {
            avPlayer.insert(item, after: avPlayer.items().last)
        }
    }

    /// After queue edits, drop preloaded items and re-preload the true next.
    private func rebuildUpcoming() {
        let items = avPlayer.items()
        for item in items.dropFirst() { avPlayer.remove(item) }
        if avPlayer.currentItem != nil { enqueueNext() }
    }

    private func observeStatus(_ item: AVPlayerItem) {
        statusObservation?.invalidate()
        isBuffering = true
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.isBuffering = false
                    let d = item.duration.seconds
                    if d.isFinite, d > 0 { self.duration = d }
                case .failed:
                    self.isBuffering = false
                    self.errorMessage = item.error?.localizedDescription
                        ?? "Playback failed. Check the stream format or bitrate setting."
                default: break
                }
            }
        }
    }

    private func itemEnded(_ item: AVPlayerItem?) {
        if sleepAtTrackEnd {
            sleepAtTrackEnd = false
            pause()
            return
        }
        // AVQueuePlayer auto-advances when a next item is preloaded.
        if avPlayer.currentItem != nil, avPlayer.currentItem !== item {
            if index + 1 < queue.count { index += 1 }
            else if repeatMode == .all { index = 0 }
            onTrackChanged()
            enqueueNext()
            if isPlaying { avPlayer.rate = speed }
            return
        }
        // Nothing preloaded: end of queue (or repeat-one).
        if repeatMode == .one { loadCurrent(autoplay: true); return }
        if index + 1 < queue.count { jump(to: index + 1); return }
        if repeatMode == .all, !queue.isEmpty { jump(to: 0); return }
        isPlaying = false
        elapsed = duration
        updateNowPlaying()
        persistQueue()
    }

    private func onTrackChanged() {
        guard let song = current else { return }
        elapsed = 0
        duration = song.durationSeconds
        scrobbledCurrent = false
        nowPlayingArtwork = nil
        applyReplayGain(song)
        DownloadManager.shared.markPlayed(song.id)
        PlayStats.shared.record(song)
        autoDownloadTask?.cancel()
        let songCopy = song
        autoDownloadTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, self.current?.id == songCopy.id, self.isPlaying else { return }
            DownloadManager.shared.autoDownloadIfEnabled(songCopy)
        }
        updateNowPlaying()
        persistQueue()
        if scrobbling {
            Task { await client?.scrobble(id: song.id, submission: false) }
        }
        Task {
            if let img = await ArtworkCache.shared.image(id: song.coverArt, size: 768, client: client) {
                nowPlayingArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                updateNowPlaying()
            }
        }
    }

    private func tick(_ time: CMTime) {
        let t = time.seconds
        if t.isFinite { elapsed = t }
        if let item = avPlayer.currentItem {
            let d = item.duration.seconds
            if d.isFinite, d > 0 { duration = d }
            isBuffering = item.isPlaybackBufferEmpty && isPlaying
        }
        maybeCrossfade()
        if scrobbling, !scrobbledCurrent, let song = current, duration > 30,
           elapsed >= min(duration / 2, 240) {
            scrobbledCurrent = true
            Task { await client?.scrobble(id: song.id, submission: true) }
        }
        updateNowPlaying()
    }

    private func updateNowPlaying() {
        guard let song = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist ?? "",
            MPMediaItemPropertyAlbumTitle: song.album ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(speed) : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let art = nowPlayingArtwork { info[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Sleep / gain / fade

    func setSleep(minutes: Int) {
        sleepMinutes = minutes
        sleepAtTrackEnd = false
        sleepTask?.cancel()
        guard minutes > 0 else { return }
        sleepTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            // Gentle 8-second fade, then pause.
            for step in stride(from: 10, through: 0, by: -1) {
                self.avPlayer.volume = Float(step) / 10 * self.baseVolume
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
            self.pause()
            self.avPlayer.volume = self.baseVolume
            self.sleepMinutes = 0
        }
    }
    func setSleepAtTrackEnd() {
        sleepTask?.cancel(); sleepMinutes = 0; sleepAtTrackEnd = true
    }
    func cancelSleep() {
        sleepTask?.cancel(); sleepMinutes = 0; sleepAtTrackEnd = false
    }

    private var baseVolume: Float = 1
    private func applyReplayGain(_ song: Song) {
        let mode = AppSettings.shared.replayGainMode
        var gainDb: Double?
        if mode == "track" { gainDb = song.replayGain?.trackGain }
        else if mode == "album" { gainDb = song.replayGain?.albumGain ?? song.replayGain?.trackGain }
        if let g = gainDb {
            // Reference -14 LUFS-ish headroom: attenuate only, never boost past 1.
            baseVolume = Float(min(1.0, pow(10.0, (g - 2.0) / 20.0)))
        } else {
            baseVolume = 1
        }
        if fadeTask == nil { avPlayer.volume = baseVolume }
    }

    /// Fade transition (AVQueuePlayer has one output; true overlap would
    /// need a second player and risks queue state). Fades out over the
    /// configured seconds, advances, fades back in.
    private func maybeCrossfade() {
        let fade = AppSettings.shared.crossfadeSeconds
        guard fade > 0, isPlaying, duration > fade + 5,
              repeatMode != .one, index + 1 < queue.count,
              let song = current, crossfadeArmedFor != song.id,
              duration - elapsed <= fade else { return }
        crossfadeArmedFor = song.id
        fadeTask?.cancel()
        fadeTask = Task {
            let steps = 20
            for step in stride(from: steps, through: 0, by: -1) {
                guard !Task.isCancelled else { return }
                self.avPlayer.volume = self.baseVolume * Float(step) / Float(steps)
                try? await Task.sleep(nanoseconds: UInt64(fade / Double(steps) * 1_000_000_000))
            }
            self.next()
            for step in 0...steps {
                guard !Task.isCancelled else { return }
                self.avPlayer.volume = self.baseVolume * Float(step) / Float(steps)
                try? await Task.sleep(nanoseconds: 60_000_000)
            }
            self.avPlayer.volume = self.baseVolume
            self.fadeTask = nil
        }
    }

    /// Internet radio: single live stream, no queue semantics.
    func playRadio(_ station: RadioStation) {
        guard let url = URL(string: station.streamUrl) else {
            errorMessage = "That station address doesn't look right."
            return
        }
        configureSessionIfNeeded()
        queue = []; index = -1
        avPlayer.removeAllItems()
        let item = AVPlayerItem(url: url)
        avPlayer.insert(item, after: nil)
        try? AVAudioSession.sharedInstance().setActive(true)
        avPlayer.rate = 1
        isPlaying = true
        elapsed = 0; duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: station.name,
            MPMediaItemPropertyArtist: "Internet radio",
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
    }

    // MARK: Persistence

    private struct SavedQueue: Codable {
        var songs: [Song]; var index: Int; var position: Double
    }
    private func persistQueue() {
        guard !queue.isEmpty else { return }
        let saved = SavedQueue(songs: queue, index: index, position: elapsed)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: "savedQueue")
        }
        let ids = queue.map(\.id), cur = current?.id, pos = Int(elapsed * 1000)
        Task { await client?.savePlayQueue(ids: ids, current: cur, positionMs: pos) }
    }
    func restoreQueue() {
        guard let data = UserDefaults.standard.data(forKey: "savedQueue"),
              let saved = try? JSONDecoder().decode(SavedQueue.self, from: data),
              !saved.songs.isEmpty else { return }
        queue = saved.songs
        index = min(max(saved.index, 0), saved.songs.count - 1)
        duration = current?.durationSeconds ?? 0
        elapsed = saved.position
        // Load paused so mini-player + lock screen are ready; seek after load.
        loadCurrent(autoplay: false)
        if saved.position > 1 { seek(to: saved.position) }
        isPlaying = false
        avPlayer.pause()
    }
}
