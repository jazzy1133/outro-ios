import Foundation
import Combine
import AVFoundation

/// Local listening stats (plays recorded on this device).
@MainActor
final class PlayStats: ObservableObject {
    static let shared = PlayStats()
    struct Entry: Codable { var song: Song; var plays: Int; var lastPlayed: Date }
    @Published private(set) var entries: [String: Entry] = [:]
    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("play-stats.json")
    }
    private init() {
        if let data = try? Data(contentsOf: file),
           let list = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = Dictionary(uniqueKeysWithValues: list.map { ($0.song.id, $0) })
        }
    }
    func record(_ song: Song) {
        var e = entries[song.id] ?? Entry(song: song, plays: 0, lastPlayed: Date())
        e.plays += 1; e.lastPlayed = Date(); e.song = song
        entries[song.id] = e
        if let data = try? JSONEncoder().encode(Array(entries.values)) {
            try? data.write(to: file, options: .atomic)
        }
    }
    var totalPlays: Int { entries.values.reduce(0) { $0 + $1.plays } }
    var totalMinutes: Int {
        entries.values.reduce(0) { $0 + $1.plays * ($1.song.duration ?? 0) } / 60
    }
    var topSongs: [Entry] { entries.values.sorted { $0.plays > $1.plays } }
    var topArtists: [(name: String, plays: Int)] {
        var map: [String: Int] = [:]
        for e in entries.values { map[e.song.artist ?? "Unknown", default: 0] += e.plays }
        return map.map { (name: $0.key, plays: $0.value) }.sorted { $0.plays > $1.plays }
    }
    var recentlyPlayed: [Entry] { entries.values.sorted { $0.lastPlayed > $1.lastPlayed } }
}

/// Real waveform peaks for downloaded files (decoded once, cached).
/// Streamed songs keep the stylized waveform — decoding a whole stream
/// just for peaks would burn data and battery.
enum WaveformPeaks {
    private static var cache: [String: [CGFloat]] = [:]

    @MainActor
    static func peaks(songId: String, count: Int = 48) async -> [CGFloat]? {
        if let hit = cache[songId] { return hit }
        guard let url = DownloadManager.shared.localURL(for: songId) else { return nil }
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 8000,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        reader.add(output)
        guard reader.startReading() else { return nil }
        var samples: [Int16] = []
        while reader.status == .reading, let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                        totalLengthOut: &length, dataPointerOut: &pointer)
            guard let pointer, length >= 2 else { continue }
            let count16 = length / 2
            pointer.withMemoryRebound(to: Int16.self, capacity: count16) { p in
                samples.append(contentsOf: UnsafeBufferPointer(start: p, count: count16))
            }
            if samples.count > 8_000_000 { break } // safety bound
        }
        guard samples.count > count else { return nil }
        let bucket = samples.count / count
        var peaks: [CGFloat] = []
        for i in 0..<count {
            let slice = samples[(i * bucket)..<min(samples.count, (i + 1) * bucket)]
            let peak = slice.map { abs(Int($0)) }.max() ?? 0
            peaks.append(CGFloat(6 + Double(peak) / 32768.0 * 38))
        }
        cache[songId] = peaks
        return peaks
    }
}
