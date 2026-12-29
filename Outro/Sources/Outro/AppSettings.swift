import Foundation
import Combine

/// User preferences, persisted in UserDefaults and exportable as JSON.
/// Defaults follow the house rule: useful features on.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var autoDownload: Bool { didSet { d.set(autoDownload, forKey: "autoDownload") } }
    @Published var autoDownloadWiFiOnly: Bool { didSet { d.set(autoDownloadWiFiOnly, forKey: "autoDownloadWiFiOnly") } }
    /// Storage cap for auto-downloads in GB; 0 = unlimited.
    @Published var downloadCapGB: Double { didSet { d.set(downloadCapGB, forKey: "downloadCapGB") } }
    @Published var replayGainMode: String { didSet { d.set(replayGainMode, forKey: "replayGainMode") } } // off|track|album
    @Published var crossfadeSeconds: Double { didSet { d.set(crossfadeSeconds, forKey: "crossfadeSeconds") } }
    @Published var gridColumns: Int { didSet { d.set(gridColumns, forKey: "gridColumns") } }
    @Published var albumSort: String { didSet { d.set(albumSort, forKey: "albumSort") } }
    @Published var songSort: String { didSet { d.set(songSort, forKey: "songSort") } }
    @Published var eqPreset: String { didSet { d.set(eqPreset, forKey: "eqPreset") } }
    @Published var lyricsOffset: Double { didSet { d.set(lyricsOffset, forKey: "lyricsOffset") } }
    @Published var pinnedIds: [String] { didSet { d.set(pinnedIds, forKey: "pinnedIds") } }

    private init() {
        autoDownload = d.object(forKey: "autoDownload") as? Bool ?? true
        autoDownloadWiFiOnly = d.object(forKey: "autoDownloadWiFiOnly") as? Bool ?? false
        downloadCapGB = d.object(forKey: "downloadCapGB") as? Double ?? 5
        replayGainMode = d.string(forKey: "replayGainMode") ?? "track"
        crossfadeSeconds = d.object(forKey: "crossfadeSeconds") as? Double ?? 0
        gridColumns = d.object(forKey: "gridColumns") as? Int ?? 2
        albumSort = d.string(forKey: "albumSort") ?? "name"
        songSort = d.string(forKey: "songSort") ?? "title"
        eqPreset = d.string(forKey: "eqPreset") ?? "flat"
        lyricsOffset = d.object(forKey: "lyricsOffset") as? Double ?? 0
        pinnedIds = d.stringArray(forKey: "pinnedIds") ?? []
    }

    func togglePin(_ id: String) {
        if pinnedIds.contains(id) { pinnedIds.removeAll { $0 == id } }
        else { pinnedIds.insert(id, at: 0) }
    }
    func isPinned(_ id: String) -> Bool { pinnedIds.contains(id) }

    struct Export: Codable {
        var autoDownload: Bool; var autoDownloadWiFiOnly: Bool
        var downloadCapGB: Double; var replayGainMode: String
        var crossfadeSeconds: Double; var gridColumns: Int
        var albumSort: String; var songSort: String
        var eqPreset: String; var lyricsOffset: Double; var pinnedIds: [String]
    }
    func exportData() -> Data? {
        try? JSONEncoder().encode(Export(
            autoDownload: autoDownload, autoDownloadWiFiOnly: autoDownloadWiFiOnly,
            downloadCapGB: downloadCapGB, replayGainMode: replayGainMode,
            crossfadeSeconds: crossfadeSeconds, gridColumns: gridColumns,
            albumSort: albumSort, songSort: songSort, eqPreset: eqPreset,
            lyricsOffset: lyricsOffset, pinnedIds: pinnedIds))
    }
    func importData(_ data: Data) -> Bool {
        guard let e = try? JSONDecoder().decode(Export.self, from: data) else { return false }
        autoDownload = e.autoDownload; autoDownloadWiFiOnly = e.autoDownloadWiFiOnly
        downloadCapGB = e.downloadCapGB; replayGainMode = e.replayGainMode
        crossfadeSeconds = e.crossfadeSeconds; gridColumns = min(3, max(2, e.gridColumns))
        albumSort = e.albumSort; songSort = e.songSort; eqPreset = e.eqPreset
        lyricsOffset = e.lyricsOffset; pinnedIds = e.pinnedIds
        return true
    }
}
