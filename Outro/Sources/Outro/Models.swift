import Foundation

/// Pure layout arithmetic shared by views and Tests. Every fixed-size
/// element must derive from the container width, never exceed it:
/// a 520pt background artwork once sized the whole player ZStack to
/// 520pt on a 402pt screen, clipping ~59pt off each edge.
enum LayoutMath {
    /// Player content column: screen width, capped for large screens.
    static func playerContentWidth(container: Double) -> Double {
        min(container, 520)
    }
    /// Inner width after horizontal padding.
    static func innerWidth(container: Double, padding: Double) -> Double {
        max(0, container - 2 * padding)
    }
    /// Waveform bar width so bars+spacing exactly fill `width`.
    static func waveformBarWidth(width: Double, bars: Int, spacing: Double) -> Double {
        guard bars > 0 else { return 0 }
        return max(0, (width - Double(bars - 1) * spacing) / Double(bars))
    }
    /// Transport row natural width (shuffle/prev/play/next/repeat).
    static let transportWidth: Double = 44 + 52 + 82 + 52 + 44 + 4 * 12
    /// Grid cell width for `columns` with page padding + spacing.
    static func gridCellWidth(container: Double, columns: Int,
                              padding: Double, spacing: Double) -> Double {
        max(0, (container - 2 * padding - Double(columns - 1) * spacing) / Double(columns))
    }
}


// MARK: - Resilient decoding
// Navidrome/Subsonic JSON is polymorphic in the wild: a one-item list may
// arrive as a bare object, numbers may arrive as strings, ids may be
// numeric. One such field must never empty a whole screen, so every list
// and number below decodes flexibly and lossily (bad items are dropped,
// good items survive).
struct Lossy<T: Decodable>: Decodable {
    var value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
extension KeyedDecodingContainer {
    func flexArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T]? {
        if let arr = try? decode([Lossy<T>].self, forKey: key) {
            return arr.compactMap(\.value)
        }
        if let single = try? decode(T.self, forKey: key) { return [single] }
        return nil
    }
    func flexInt(forKey key: Key) -> Int? {
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        if let s = try? decode(String.self, forKey: key) { return Int(s) }
        return nil
    }
    func flexString(forKey key: Key) -> String? {
        if let s = try? decode(String.self, forKey: key) { return s }
        if let i = try? decode(Int.self, forKey: key) { return String(i) }
        if let d = try? decode(Double.self, forKey: key) { return String(Int(d)) }
        if let b = try? decode(Bool.self, forKey: key) { return b ? "true" : nil }
        return nil
    }
}

struct Song: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var album: String?
    var artist: String?
    var albumId: String?
    var artistId: String?
    var track: Int?
    var year: Int?
    var genre: String?
    var coverArt: String?
    var duration: Int?
    var bitRate: Int?
    var suffix: String?
    var playCount: Int?
    var starred: String?
    var replayGain: ReplayGain?
    var isStarred: Bool { starred != nil }
    enum CodingKeys: String, CodingKey {
        case id, title, album, artist, albumId, artistId, track, year, genre
        case coverArt, duration, bitRate, suffix, playCount, starred, replayGain
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(forKey: .id) ?? ""
        title = c.flexString(forKey: .title) ?? "Unknown"
        album = c.flexString(forKey: .album)
        artist = c.flexString(forKey: .artist)
        albumId = c.flexString(forKey: .albumId)
        artistId = c.flexString(forKey: .artistId)
        track = c.flexInt(forKey: .track)
        year = c.flexInt(forKey: .year)
        genre = c.flexString(forKey: .genre)
        coverArt = c.flexString(forKey: .coverArt)
        duration = c.flexInt(forKey: .duration)
        bitRate = c.flexInt(forKey: .bitRate)
        suffix = c.flexString(forKey: .suffix)
        playCount = c.flexInt(forKey: .playCount)
        starred = c.flexString(forKey: .starred)
        replayGain = try? c.decode(ReplayGain.self, forKey: .replayGain)
    }
    var durationSeconds: Double { Double(duration ?? 0) }
    /// First credited artist only: "A & B" / "A feat. B" -> "A".
    var firstArtistName: String? {
        guard let artist, !artist.isEmpty else { return nil }
        var name = artist
        for sep in [" feat. ", " featuring ", " ft. ", " & ", " x ", " / ", "; "] {
            if let r = name.range(of: sep, options: .caseInsensitive) {
                name = String(name[..<r.lowerBound]); break
            }
        }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? artist : trimmed
    }
}

struct Album: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var artist: String?
    var artistId: String?
    var coverArt: String?
    var songCount: Int?
    var duration: Int?
    var year: Int?
    var genre: String?
    var starred: String?
    var song: [Song]?
    enum CodingKeys: String, CodingKey {
        case id, name, title, artist, artistId, coverArt, songCount, duration, year, genre, starred, song
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(forKey: .id) ?? ""
        name = c.flexString(forKey: .name) ?? c.flexString(forKey: .title) ?? "Unknown Album"
        artist = c.flexString(forKey: .artist)
        artistId = c.flexString(forKey: .artistId)
        coverArt = c.flexString(forKey: .coverArt)
        songCount = c.flexInt(forKey: .songCount)
        duration = c.flexInt(forKey: .duration)
        year = c.flexInt(forKey: .year)
        genre = c.flexString(forKey: .genre)
        starred = c.flexString(forKey: .starred)
        song = c.flexArray(Song.self, forKey: .song)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(artist, forKey: .artist)
        try c.encodeIfPresent(artistId, forKey: .artistId)
        try c.encodeIfPresent(coverArt, forKey: .coverArt)
        try c.encodeIfPresent(songCount, forKey: .songCount)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(genre, forKey: .genre)
        try c.encodeIfPresent(starred, forKey: .starred)
        try c.encodeIfPresent(song, forKey: .song)
    }
}

struct Artist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var albumCount: Int?
    var coverArt: String?
    var starred: String?
    var album: [Album]?
    enum CodingKeys: String, CodingKey { case id, name, albumCount, coverArt, starred, album }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(forKey: .id) ?? ""
        name = c.flexString(forKey: .name) ?? "Unknown Artist"
        albumCount = c.flexInt(forKey: .albumCount)
        coverArt = c.flexString(forKey: .coverArt)
        starred = c.flexString(forKey: .starred)
        album = c.flexArray(Album.self, forKey: .album)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(albumCount, forKey: .albumCount)
        try c.encodeIfPresent(coverArt, forKey: .coverArt)
        try c.encodeIfPresent(starred, forKey: .starred)
        try c.encodeIfPresent(album, forKey: .album)
    }
}

struct Playlist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var songCount: Int?
    var duration: Int?
    var coverArt: String?
    var entry: [Song]?
    enum CodingKeys: String, CodingKey { case id, name, songCount, duration, coverArt, entry }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(forKey: .id) ?? ""
        name = c.flexString(forKey: .name) ?? "Playlist"
        songCount = c.flexInt(forKey: .songCount)
        duration = c.flexInt(forKey: .duration)
        coverArt = c.flexString(forKey: .coverArt)
        entry = c.flexArray(Song.self, forKey: .entry)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(songCount, forKey: .songCount)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(coverArt, forKey: .coverArt)
        try c.encodeIfPresent(entry, forKey: .entry)
    }
}

struct Genre: Codable, Identifiable, Hashable {
    var value: String
    var songCount: Int?
    var albumCount: Int?
    var id: String { value }
    enum CodingKeys: String, CodingKey { case value, songCount, albumCount }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = c.flexString(forKey: .value) ?? ""
        songCount = c.flexInt(forKey: .songCount)
        albumCount = c.flexInt(forKey: .albumCount)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(value, forKey: .value)
        try c.encodeIfPresent(songCount, forKey: .songCount)
        try c.encodeIfPresent(albumCount, forKey: .albumCount)
    }
}

struct Envelope: Decodable {
    var response: Payload
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
}

struct Payload: Decodable {
    var status: String
    var version: String?
    var error: APIErrorBody?
    var artists: ArtistsBox?
    var artist: Artist?
    var album: Album?
    var albumList: AlbumListBox?
    var albumList2: AlbumListBox?
    var playlists: PlaylistsBox?
    var playlist: Playlist?
    var searchResult3: SearchBox?
    var randomSongs: SongsBox?
    var starred: StarredBox?
    var starred2: StarredBox?
    var genres: GenresBox?
    var songsByGenre: SongsBox?
    var playQueue: PlayQueueBox?
    var similarSongs: SongsBox?
    var similarSongs2: SongsBox?
    var topSongs: SongsBox?
    var artistInfo: ArtistInfo?
    var artistInfo2: ArtistInfo?
    var internetRadioStations: RadioBox?
    var lyricsList: LyricsListBox?
}


struct APIErrorBody: Decodable { var code: Int; var message: String?
    enum CodingKeys: String, CodingKey { case code, message }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.flexInt(forKey: .code) ?? 0
        message = c.flexString(forKey: .message)
    }
}
struct ArtistsBox: Decodable { var index: [ArtistIndex]?
    enum CodingKeys: String, CodingKey { case index }
    init(from decoder: Decoder) throws {
        index = try decoder.container(keyedBy: CodingKeys.self).flexArray(ArtistIndex.self, forKey: .index)
    }
}
struct ArtistIndex: Decodable { var name: String; var artist: [Artist]?
    enum CodingKeys: String, CodingKey { case name, artist }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.flexString(forKey: .name) ?? ""
        artist = c.flexArray(Artist.self, forKey: .artist)
    }
}
struct AlbumListBox: Decodable { var album: [Album]?
    enum CodingKeys: String, CodingKey { case album }
    init(from decoder: Decoder) throws {
        album = try decoder.container(keyedBy: CodingKeys.self).flexArray(Album.self, forKey: .album)
    }
}
struct PlaylistsBox: Decodable { var playlist: [Playlist]?
    enum CodingKeys: String, CodingKey { case playlist }
    init(from decoder: Decoder) throws {
        playlist = try decoder.container(keyedBy: CodingKeys.self).flexArray(Playlist.self, forKey: .playlist)
    }
}
struct SearchBox: Decodable { var artist: [Artist]?; var album: [Album]?; var song: [Song]?
    init(artist: [Artist]? = nil, album: [Album]? = nil, song: [Song]? = nil) { self.artist = artist; self.album = album; self.song = song }
    enum CodingKeys: String, CodingKey { case artist, album, song }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        artist = c.flexArray(Artist.self, forKey: .artist)
        album = c.flexArray(Album.self, forKey: .album)
        song = c.flexArray(Song.self, forKey: .song)
    }
}
struct SongsBox: Decodable { var song: [Song]?
    enum CodingKeys: String, CodingKey { case song }
    init(from decoder: Decoder) throws {
        song = try decoder.container(keyedBy: CodingKeys.self).flexArray(Song.self, forKey: .song)
    }
}
struct StarredBox: Decodable { var artist: [Artist]?; var album: [Album]?; var song: [Song]?
    init(artist: [Artist]? = nil, album: [Album]? = nil, song: [Song]? = nil) { self.artist = artist; self.album = album; self.song = song }
    enum CodingKeys: String, CodingKey { case artist, album, song }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        artist = c.flexArray(Artist.self, forKey: .artist)
        album = c.flexArray(Album.self, forKey: .album)
        song = c.flexArray(Song.self, forKey: .song)
    }
}
struct GenresBox: Decodable { var genre: [Genre]?
    enum CodingKeys: String, CodingKey { case genre }
    init(from decoder: Decoder) throws {
        genre = try decoder.container(keyedBy: CodingKeys.self).flexArray(Genre.self, forKey: .genre)
    }
}
struct PlayQueueBox: Decodable { var current: String?; var position: Int?; var entry: [Song]?
    enum CodingKeys: String, CodingKey { case current, position, entry }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        current = c.flexString(forKey: .current)
        position = c.flexInt(forKey: .position)
        entry = c.flexArray(Song.self, forKey: .entry)
    }
}

// MARK: - 0.4.0 additions

extension KeyedDecodingContainer {
    func flexDouble(forKey key: Key) -> Double? {
        if let d = try? decode(Double.self, forKey: key) { return d }
        if let i = try? decode(Int.self, forKey: key) { return Double(i) }
        if let s = try? decode(String.self, forKey: key) { return Double(s) }
        return nil
    }
}

struct ReplayGain: Codable, Hashable {
    var trackGain: Double?
    var albumGain: Double?
    var trackPeak: Double?
    var albumPeak: Double?
    enum CodingKeys: String, CodingKey { case trackGain, albumGain, trackPeak, albumPeak }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trackGain = c.flexDouble(forKey: .trackGain)
        albumGain = c.flexDouble(forKey: .albumGain)
        trackPeak = c.flexDouble(forKey: .trackPeak)
        albumPeak = c.flexDouble(forKey: .albumPeak)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(trackGain, forKey: .trackGain)
        try c.encodeIfPresent(albumGain, forKey: .albumGain)
        try c.encodeIfPresent(trackPeak, forKey: .trackPeak)
        try c.encodeIfPresent(albumPeak, forKey: .albumPeak)
    }
}

struct ArtistInfo: Decodable {
    var biography: String?
    var similarArtist: [Artist]?
    enum CodingKeys: String, CodingKey { case biography, similarArtist }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        biography = c.flexString(forKey: .biography)
        similarArtist = c.flexArray(Artist.self, forKey: .similarArtist)
    }
}

struct RadioStation: Decodable, Identifiable, Hashable {
    var id: String
    var name: String
    var streamUrl: String
    var homePageUrl: String?
    enum CodingKeys: String, CodingKey { case id, name, streamUrl, homePageUrl }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexString(forKey: .id) ?? ""
        name = c.flexString(forKey: .name) ?? "Station"
        streamUrl = c.flexString(forKey: .streamUrl) ?? ""
        homePageUrl = c.flexString(forKey: .homePageUrl)
    }
}

struct RadioBox: Decodable { var internetRadioStation: [RadioStation]?
    enum CodingKeys: String, CodingKey { case internetRadioStation }
    init(from decoder: Decoder) throws {
        internetRadioStation = try decoder.container(keyedBy: CodingKeys.self)
            .flexArray(RadioStation.self, forKey: .internetRadioStation)
    }
}

struct StructuredLyrics: Decodable {
    var synced: Bool?
    var line: [StructuredLine]?
    enum CodingKeys: String, CodingKey { case synced, line }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        synced = try? c.decode(Bool.self, forKey: .synced)
        line = c.flexArray(StructuredLine.self, forKey: .line)
    }
}
struct StructuredLine: Decodable {
    var start: Int?
    var value: String?
    enum CodingKeys: String, CodingKey { case start, value }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.flexInt(forKey: .start)
        value = c.flexString(forKey: .value)
    }
}
struct LyricsListBox: Decodable { var structuredLyrics: [StructuredLyrics]?
    enum CodingKeys: String, CodingKey { case structuredLyrics }
    init(from decoder: Decoder) throws {
        structuredLyrics = try decoder.container(keyedBy: CodingKeys.self)
            .flexArray(StructuredLyrics.self, forKey: .structuredLyrics)
    }
}

extension Album {
    init(id: String, name: String) {
        self.id = id; self.name = name
    }
}
extension Artist {
    init(id: String, name: String) {
        self.id = id; self.name = name
    }
}
