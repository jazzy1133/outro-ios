import Foundation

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
}

struct Artist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var albumCount: Int?
    var coverArt: String?
    var starred: String?
    var album: [Album]?
}

struct Playlist: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var songCount: Int?
    var duration: Int?
    var coverArt: String?
    var entry: [Song]?
}

struct Genre: Codable, Identifiable, Hashable {
    var value: String
    var songCount: Int?
    var albumCount: Int?
    var id: String { value }
    enum CodingKeys: String, CodingKey { case value, songCount, albumCount }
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

struct APIErrorBody: Decodable { var code: Int; var message: String? }
struct ArtistsBox: Decodable { var index: [ArtistIndex]? }
struct ArtistIndex: Decodable { var name: String; var artist: [Artist]? }
struct AlbumListBox: Decodable { var album: [Album]? }
struct PlaylistsBox: Decodable { var playlist: [Playlist]? }
struct SearchBox: Decodable { var artist: [Artist]?; var album: [Album]?; var song: [Song]? }
struct SongsBox: Decodable { var song: [Song]? }
struct StarredBox: Decodable { var artist: [Artist]?; var album: [Album]?; var song: [Song]? }
struct GenresBox: Decodable { var genre: [Genre]? }
struct PlayQueueBox: Decodable { var current: String?; var position: Int?; var entry: [Song]? }
