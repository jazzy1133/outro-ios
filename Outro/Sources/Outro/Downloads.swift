import Foundation
import Combine
import Network

struct DownloadRecord: Codable, Identifiable {
    var song: Song
    var fileName: String
    var bytes: Int64
    var manual: Bool
    var downloadedAt: Date
    var lastPlayedAt: Date?
    var id: String { song.id }
}

/// Offline downloads. Files live in Documents/Downloads so they survive
/// guest-app updates and host refresh in LiveContainer; the index is JSON
/// beside them. Foreground URLSession downloads (background sessions are
/// unreliable for LiveContainer guests) with a serial queue.
@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()
    @Published private(set) var records: [String: DownloadRecord] = [:]
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []

    private var client: SubsonicClient?
    private var queue: [(Song, Bool)] = []
    private var activeId: String?
    private let monitor = NWPathMonitor()
    private var onWiFi = true

    private var dir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var indexURL: URL { dir.appendingPathComponent("index.json") }

    private init() {
        if let data = try? Data(contentsOf: indexURL),
           let list = try? JSONDecoder().decode([DownloadRecord].self, from: data) {
            for r in list where FileManager.default.fileExists(
                atPath: dir.appendingPathComponent(r.fileName).path) {
                records[r.id] = r
            }
        }
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.onWiFi = path.usesInterfaceType(.wifi) }
        }
        monitor.start(queue: DispatchQueue(label: "outro.netpath"))
    }

    func attach(client: SubsonicClient?) { self.client = client }
    func isDownloaded(_ id: String) -> Bool { records[id] != nil }
    func isDownloading(_ id: String) -> Bool { progress[id] != nil || queue.contains { $0.0.id == id } }
    var totalBytes: Int64 { records.values.reduce(0) { $0 + $1.bytes } }
    var sortedRecords: [DownloadRecord] {
        records.values.sorted { $0.downloadedAt > $1.downloadedAt }
    }

    func localURL(for songId: String) -> URL? {
        guard let r = records[songId] else { return nil }
        let url = dir.appendingPathComponent(r.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func download(_ song: Song, manual: Bool) {
        guard records[song.id] == nil, !isDownloading(song.id), client != nil else { return }
        failed.remove(song.id)
        queue.append((song, manual))
        progress[song.id] = 0
        pump()
    }

    /// Auto-download on sustained play. Cellular allowed unless the user
    /// turned on Wi-Fi-only (house rule: playing song downloads either way).
    func autoDownloadIfEnabled(_ song: Song) {
        let s = AppSettings.shared
        guard s.autoDownload else { return }
        if s.autoDownloadWiFiOnly && !onWiFi { return }
        download(song, manual: false)
    }

    func markPlayed(_ id: String) {
        guard var r = records[id] else { return }
        r.lastPlayedAt = Date()
        records[id] = r
        saveIndex()
    }

    func delete(_ id: String) {
        if let r = records[id] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(r.fileName))
        }
        records[id] = nil
        saveIndex()
    }
    func deleteAllAuto() {
        for r in records.values where !r.manual { delete(r.id) }
    }

    private func pump() {
        guard activeId == nil, !queue.isEmpty else { return }
        let (song, manual) = queue.removeFirst()
        activeId = song.id
        Task { await perform(song, manual: manual) }
    }

    private func perform(_ song: Song, manual: Bool) async {
        defer { activeId = nil; progress[song.id] = nil; pump() }
        guard let client, let url = client.downloadURL(songId: song.id) else {
            failed.insert(song.id); return
        }
        let ext = (song.suffix?.lowercased()).flatMap { $0.isEmpty ? nil : $0 } ?? "mp3"
        let fileName = "\(song.id).\(ext)"
        let dest = dir.appendingPathComponent(fileName)
        let part = dir.appendingPathComponent(fileName + ".part")
        do {
            let (tmp, response) = try await URLSession.shared.download(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                throw OutroError.network("Download failed (\(http.statusCode)).")
            }
            try? FileManager.default.removeItem(at: part)
            try FileManager.default.moveItem(at: tmp, to: part)
            let size = (try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? Int64) ?? 0
            guard size > 10_000 else { // reject error pages / truncated files
                try? FileManager.default.removeItem(at: part)
                throw OutroError.network("Download looked incomplete.")
            }
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: part, to: dest)
            records[song.id] = DownloadRecord(
                song: song, fileName: fileName, bytes: size, manual: manual,
                downloadedAt: Date(), lastPlayedAt: nil)
            saveIndex()
            enforceCap()
            // Cache artwork beside the download for offline lists.
            _ = await ArtworkCache.shared.image(id: song.coverArt, size: 384, client: client)
        } catch {
            failed.insert(song.id)
        }
    }

    /// Cap applies to auto-downloads only; manual downloads are never evicted.
    private func enforceCap() {
        let capGB = AppSettings.shared.downloadCapGB
        guard capGB > 0 else { return }
        let cap = Int64(capGB * 1_000_000_000)
        var auto = records.values.filter { !$0.manual }
            .sorted { ($0.lastPlayedAt ?? $0.downloadedAt) < ($1.lastPlayedAt ?? $1.downloadedAt) }
        while totalBytes > cap, let victim = auto.first {
            delete(victim.id)
            auto.removeFirst()
        }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(Array(records.values)) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
