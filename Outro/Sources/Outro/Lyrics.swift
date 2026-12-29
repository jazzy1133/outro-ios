import Foundation

struct LyricLine: Identifiable, Equatable {
    var time: Double
    var text: String
    var id: Double { time }
}

struct LyricsResult {
    var lines: [LyricLine]
    var plain: String?
    var source: String
    var isSynced: Bool { !lines.isEmpty }
}

struct LrclibRecord: Codable, Identifiable {
    var id: Int?
    var trackName: String?
    var artistName: String?
    var albumName: String?
    var duration: Double?
    var syncedLyrics: String?
    var plainLyrics: String?
    var instrumental: Bool?
}

/// Synced lyrics: server (OpenSubsonic getLyricsBySongId) first when it has
/// them, then LRCLIB exact get, then LRCLIB search scored by title/artist/
/// duration. Results cached on disk per song.
@MainActor
final class LyricsService {
    static let shared = LyricsService()
    private var cache: [String: LyricsResult] = [:]

    private var cacheDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("LyricsCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func lyrics(for song: Song, client: SubsonicClient?) async -> LyricsResult? {
        if let hit = cache[song.id] { return hit }
        let file = cacheDir.appendingPathComponent("\(song.id).json")
        if let data = try? Data(contentsOf: file),
           let rec = try? JSONDecoder().decode(LrclibRecord.self, from: data),
           let result = Self.result(from: rec, source: "cache") {
            cache[song.id] = result
            return result
        }
        // Server lyrics (Navidrome OpenSubsonic) — may be synced.
        if let client, let server = await client.lyricsBySongId(song.id),
           !server.lines.isEmpty || !(server.plain ?? "").isEmpty {
            cache[song.id] = server
            return server
        }
        if let rec = await lrclibGet(song), let result = Self.result(from: rec, source: "LRCLIB") {
            store(rec, for: song.id)
            cache[song.id] = result
            return result
        }
        if let rec = await lrclibSearchBest(song), let result = Self.result(from: rec, source: "LRCLIB") {
            store(rec, for: song.id)
            cache[song.id] = result
            return result
        }
        return nil
    }

    func search(query: String) async -> [LrclibRecord] {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let list = try? JSONDecoder().decode([LrclibRecord].self, from: data)
        else { return [] }
        return list.filter { $0.syncedLyrics != nil || $0.plainLyrics != nil }
    }

    func apply(_ record: LrclibRecord, to song: Song) -> LyricsResult? {
        guard let result = Self.result(from: record, source: "LRCLIB") else { return nil }
        store(record, for: song.id)
        cache[song.id] = result
        return result
    }

    private func store(_ rec: LrclibRecord, for songId: String) {
        if let data = try? JSONEncoder().encode(rec) {
            try? data.write(to: cacheDir.appendingPathComponent("\(songId).json"), options: .atomic)
        }
    }

    private func lrclibGet(_ song: Song) async -> LrclibRecord? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [URLQueryItem(name: "artist_name", value: song.artist ?? ""),
                     URLQueryItem(name: "track_name", value: song.title),
                     URLQueryItem(name: "album_name", value: song.album ?? "")]
        if let d = song.duration, d > 0 {
            items.append(URLQueryItem(name: "duration", value: "\(d)"))
        }
        comps.queryItems = items
        guard let url = comps.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONDecoder().decode(LrclibRecord.self, from: data)
    }

    private func lrclibSearchBest(_ song: Song) async -> LrclibRecord? {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [URLQueryItem(name: "track_name", value: song.title),
                            URLQueryItem(name: "artist_name", value: song.artist ?? "")]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let list = try? JSONDecoder().decode([LrclibRecord].self, from: data)
        else { return nil }
        func norm(_ s: String?) -> String {
            (s ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        }
        let title = norm(song.title), artist = norm(song.artist)
        return list.max { a, b in score(a) < score(b) }
        func score(_ r: LrclibRecord) -> Int {
            var s = 0
            if norm(r.trackName) == title { s += 4 }
            if norm(r.artistName) == artist { s += 3 }
            if r.syncedLyrics != nil { s += 2 }
            if let d = r.duration, let sd = song.duration {
                let diff = abs(d - Double(sd))
                if diff <= 2 { s += 3 } else if diff <= 5 { s += 1 } else if diff > 15 { s -= 3 }
            }
            return s
        }
    }

    static func result(from rec: LrclibRecord, source: String) -> LyricsResult? {
        if rec.instrumental == true {
            return LyricsResult(lines: [], plain: "Instrumental", source: source)
        }
        let lines = rec.syncedLyrics.map(parseLRC) ?? []
        if lines.isEmpty && (rec.plainLyrics ?? "").isEmpty { return nil }
        return LyricsResult(lines: lines, plain: rec.plainLyrics, source: source)
    }

    static func parseLRC(_ text: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in text.split(separator: "\n") {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("[") {
                guard let close = rest.firstIndex(of: "]") else { break }
                let stamp = rest[rest.index(after: rest.startIndex)..<close]
                let parts = stamp.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) {
                    times.append(m * 60 + s)
                }
                rest = rest[rest.index(after: close)...]
            }
            let lyric = rest.trimmingCharacters(in: .whitespaces)
            for t in times { out.append(LyricLine(time: t, text: lyric)) }
        }
        return out.sorted { $0.time < $1.time }
    }
}
