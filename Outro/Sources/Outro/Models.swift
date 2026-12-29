import Foundation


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
    var isStarred: Bool { starred != nil }
    enum CodingKeys: String, CodingKey {
        case id, title, album, artist, albumId, artistId, track, year, genre
        case coverArt, duration, bitRate, suffix, playCount, starred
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
    }
    var durationSeconds: Double { Double(duration ?? 0) }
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
