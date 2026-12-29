import Foundation
import Combine
import CryptoKit
import Security

struct Credentials: Codable, Equatable {
    var server: String
    var username: String
    var password: String
    var baseURL: URL? {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        let lower = s.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            // Self-hosted servers on the LAN (private IP, .local/.lan name,
            // single-label hostname) almost always serve plain http; forcing
            // https there produces a TLS failure. Public hosts get https.
            s = (Credentials.isLocalHost(s) ? "http://" : "https://") + s
        }
        return URL(string: s)
    }

    static func isLocalHost(_ address: String) -> Bool {
        var host = address
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if host.hasPrefix("[") { // IPv6 literal
            return host.lowercased().hasPrefix("[fe80") || host == "[::1]"
        }
        if let colon = host.lastIndex(of: ":") { host = String(host[..<colon]) }
        host = host.lowercased()
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan")
            || host.hasSuffix(".home") || host.hasSuffix(".internal") { return true }
        let parts = host.split(separator: ".")
        if parts.count == 1 { return true } // single-label LAN hostname
        if parts.count == 4, let a = Int(parts[0]), let b = Int(parts[1]),
           parts.allSatisfy({ Int($0) != nil }) {
            if a == 10 || a == 127 { return true }
            if a == 172 && (16...31).contains(b) { return true }
            if a == 192 && b == 168 { return true }
            if a == 100 && (64...127).contains(b) { return true } // Tailscale CGNAT
            if a == 169 && b == 254 { return true }
            return false
        }
        return false
    }
}

enum OutroError: LocalizedError {
    case badServer, auth(String), server(String), network(String), decoding
    var errorDescription: String? {
        switch self {
        case .badServer: return "That server address doesn't look right."
        case .auth(let m): return m.isEmpty ? "Wrong username or password." : m
        case .server(let m): return m
        case .network(let m): return "Couldn't reach the server. \(m)"
        case .decoding: return "The server sent something Outro couldn't read."
        }
    }
}

final class Keychain {
    static func save(_ creds: Credentials) {
        guard let data = try? JSONEncoder().encode(creds) else { return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrAccount as String: "outro-credentials"]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
    static func load() -> Credentials? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrAccount as String: "outro-credentials",
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }
    static func clear() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrAccount as String: "outro-credentials"]
        SecItemDelete(query as CFDictionary)
    }
}

/// Last API calls, shown in Settings > Diagnostics so an empty screen is
/// never silent: endpoint, payload size, decoded counts, decode errors.
final class Diagnostics: ObservableObject {
    static let shared = Diagnostics()
    @Published var entries: [String] = []
    func record(_ line: String) {
        DispatchQueue.main.async {
            // Collapse consecutive repeats into one "×N" line.
            if let first = self.entries.first {
                let base = first.replacingOccurrences(
                    of: #" ×\d+$"#, with: "", options: .regularExpression)
                if base == line {
                    let n = Int(first.split(separator: "×").last?
                        .trimmingCharacters(in: .whitespaces) ?? "") ?? 1
                    self.entries[0] = "\(line) ×\(n + 1)"
                    return
                }
            }
            self.entries.insert(line, at: 0)
            if self.entries.count > 30 { self.entries.removeLast() }
        }
        NSLog("OutroDiag %@", line)
    }
}

final class SubsonicClient {
    let credentials: Credentials
    private let salt: String
    private let token: String
    private let session: URLSession

    init(credentials: Credentials) {
        self.credentials = credentials
        self.salt = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
        let digest = Insecure.MD5.hash(data: Data((credentials.password + salt).utf8))
        self.token = digest.map { String(format: "%02x", $0) }.joined()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 60
        cfg.waitsForConnectivity = true
        self.session = URLSession(configuration: cfg)
    }

    private func url(_ endpoint: String, _ params: [(String, String)] = []) -> URL? {
        guard let base = credentials.baseURL else { return nil }
        var comps = URLComponents(url: base.appendingPathComponent("rest/\(endpoint)"),
                                  resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "u", value: credentials.username),
                     URLQueryItem(name: "t", value: token),
                     URLQueryItem(name: "s", value: salt),
                     URLQueryItem(name: "v", value: "1.16.1"),
                     URLQueryItem(name: "c", value: "Outro"),
                     URLQueryItem(name: "f", value: "json")]
        items += params.map { URLQueryItem(name: $0.0, value: $0.1) }
        comps?.queryItems = items
        return comps?.url
    }

    func call(_ endpoint: String, _ params: [(String, String)] = []) async throws -> Payload {
        guard let url = url(endpoint, params) else { throw OutroError.badServer }
        var lastError: Error = OutroError.network("")
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 800_000_000) }
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode >= 500 {
                    throw OutroError.network("Server returned \(http.statusCode).")
                }
                let env: Envelope
                do { env = try JSONDecoder().decode(Envelope.self, from: data) }
                catch {
                    Diagnostics.shared.record("\(endpoint): DECODE ERROR \(error) (\(data.count) bytes)")
                    throw OutroError.decoding
                }
                // Routine fire-and-forget calls would flood the log and
                // bury real problems; errors above still record.
                if !["savePlayQueue.view", "scrobble.view", "ping.view"].contains(endpoint) {
                    Diagnostics.shared.record("\(endpoint): \(data.count)B albumSongs=\(env.response.album?.song?.count ?? -1) playlists=\(env.response.playlists?.playlist?.count ?? -1) starredSongs=\(env.response.starred2?.song?.count ?? -1) albums=\(env.response.albumList2?.album?.count ?? -1)")
                }
                let p = env.response
                if p.status != "ok" {
                    let code = p.error?.code ?? 0
                    let msg = p.error?.message ?? ""
                    if code == 40 || code == 41 { throw OutroError.auth(msg) }
                    throw OutroError.server(msg.isEmpty ? "Server error \(code)." : msg)
                }
                return p
            } catch let e as OutroError {
                if case .auth = e { throw e }
                if case .server = e { throw e }
                lastError = e
            } catch let urlError as URLError {
                lastError = OutroError.network(Self.describe(urlError, base: credentials.baseURL))
                // Deterministic failures won't heal on retry.
                if [.secureConnectionFailed, .serverCertificateUntrusted,
                    .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                    .serverCertificateHasUnknownRoot, .appTransportSecurityRequiresSecureConnection,
                    .cannotFindHost, .dnsLookupFailed].contains(urlError.code) {
                    throw lastError
                }
            } catch {
                lastError = OutroError.network(error.localizedDescription)
            }
        }
        throw lastError
    }

    static func describe(_ e: URLError, base: URL?) -> String {
        let isHTTPS = base?.scheme == "https"
        switch e.code {
        case .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot:
            return isHTTPS
                ? "Secure (TLS) connection failed. If this server is on your home network without HTTPS, use http:// in the address instead."
                : "Secure (TLS) connection failed."
        case .appTransportSecurityRequiresSecureConnection:
            return "iOS blocked the plain-http connection. Update Outro, or use an https:// address."
        case .cannotFindHost, .dnsLookupFailed:
            return "That host name couldn't be found. Check the server address."
        case .cannotConnectToHost:
            return "The server refused the connection. Check the address and port, and that Navidrome is running."
        case .timedOut:
            return "The server took too long to answer. Check you're on the same network, or use your remote address."
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "No network connection."
        default:
            return e.localizedDescription
        }
    }

    func ping() async throws { _ = try await call("ping.view") }

    func albumList(type: String, size: Int = 30, offset: Int = 0) async throws -> [Album] {
        let p = try await call("getAlbumList2.view",
                               [("type", type), ("size", "\(size)"), ("offset", "\(offset)")])
        return p.albumList2?.album ?? p.albumList?.album ?? []
    }
    func artists() async throws -> [Artist] {
        let p = try await call("getArtists.view")
        return (p.artists?.index ?? []).flatMap { $0.artist ?? [] }
    }
    func artist(id: String) async throws -> Artist {
        let p = try await call("getArtist.view", [("id", id)])
        guard let a = p.artist else { throw OutroError.server("Artist not found.") }
        return a
    }
    func album(id: String) async throws -> Album {
        let p = try await call("getAlbum.view", [("id", id)])
        guard let a = p.album else { throw OutroError.server("Album not found.") }
        return a
    }
    func playlists() async throws -> [Playlist] {
        let p = try await call("getPlaylists.view")
        return p.playlists?.playlist ?? []
    }
    func playlist(id: String) async throws -> Playlist {
        let p = try await call("getPlaylist.view", [("id", id)])
        guard let pl = p.playlist else { throw OutroError.server("Playlist not found.") }
        return pl
    }
    func starred() async throws -> StarredBox {
        let p = try await call("getStarred2.view")
        return p.starred2 ?? p.starred ?? StarredBox(artist: [], album: [], song: [])
    }
    func search(_ query: String) async throws -> SearchBox {
        let p = try await call("search3.view",
                               [("query", query), ("artistCount", "10"),
                                ("albumCount", "12"), ("songCount", "40")])
        return p.searchResult3 ?? SearchBox(artist: [], album: [], song: [])
    }
    func randomSongs(size: Int = 50) async throws -> [Song] {
        let p = try await call("getRandomSongs.view", [("size", "\(size)")])
        return p.randomSongs?.song ?? []
    }
    func genres() async throws -> [Genre] {
        let p = try await call("getGenres.view")
        return (p.genres?.genre ?? []).sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
    }
    func songsByGenre(_ genre: String) async throws -> [Song] {
        let p = try await call("getSongsByGenre.view", [("genre", genre), ("count", "200")])
        return p.songsByGenre?.song ?? []
    }
    func setStarred(id: String, starred: Bool) async throws {
        _ = try await call(starred ? "star.view" : "unstar.view", [("id", id)])
    }
    func scrobble(id: String, submission: Bool) async {
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        _ = try? await call("scrobble.view",
                            [("id", id), ("time", "\(ms)"), ("submission", submission ? "true" : "false")])
    }
    func savePlayQueue(ids: [String], current: String?, positionMs: Int) async {
        var params = ids.map { ("id", $0) }
        if let current { params.append(("current", current)) }
        params.append(("position", "\(positionMs)"))
        _ = try? await call("savePlayQueue.view", params)
    }

    func streamURL(songId: String, maxBitrate: Int) -> URL? {
        var params = [("id", songId)]
        if maxBitrate > 0 { params.append(("maxBitRate", "\(maxBitrate)")) }
        return url("stream.view", params)
    }
    func coverArtURL(id: String?, size: Int) -> URL? {
        guard let id, !id.isEmpty else { return nil }
        return url("getCoverArt.view", [("id", id), ("size", "\(size)")])
    }
}

// MARK: - 0.4.0 endpoints
extension SubsonicClient {
    func downloadURL(songId: String) -> URL? { url("download.view", [("id", songId)]) }

    func createPlaylist(name: String, songIds: [String] = []) async throws -> Playlist? {
        var params = [("name", name)] + songIds.map { ("songId", $0) }
        let p = try await call("createPlaylist.view", params)
        return p.playlist
    }
    func addToPlaylist(playlistId: String, songIds: [String]) async throws {
        var params = [("playlistId", playlistId)] + songIds.map { ("songIdToAdd", $0) }
        _ = try await call("updatePlaylist.view", params)
    }
    func removeFromPlaylist(playlistId: String, indexes: [Int]) async throws {
        var params = [("playlistId", playlistId)] + indexes.map { ("songIndexToRemove", "\($0)") }
        _ = try await call("updatePlaylist.view", params)
    }
    func deletePlaylist(id: String) async throws {
        _ = try await call("deletePlaylist.view", [("id", id)])
    }
    func renamePlaylist(id: String, name: String) async throws {
        _ = try await call("updatePlaylist.view", [("playlistId", id), ("name", name)])
    }
    func similarSongs(id: String, count: Int = 50) async throws -> [Song] {
        let p = try await call("getSimilarSongs2.view", [("id", id), ("count", "\(count)")])
        return p.similarSongs2?.song ?? p.similarSongs?.song ?? []
    }
    func topSongs(artist: String, count: Int = 50) async throws -> [Song] {
        let p = try await call("getTopSongs.view", [("artist", artist), ("count", "\(count)")])
        return p.topSongs?.song ?? []
    }
    func artistInfo(id: String) async throws -> ArtistInfo? {
        let p = try await call("getArtistInfo2.view", [("id", id), ("count", "12")])
        return p.artistInfo2 ?? p.artistInfo
    }
    func radioStations() async throws -> [RadioStation] {
        let p = try await call("getInternetRadioStations.view")
        return p.internetRadioStations?.internetRadioStation ?? []
    }
    func setStarredAlbum(id: String, starred: Bool) async throws {
        _ = try await call(starred ? "star.view" : "unstar.view", [("albumId", id)])
    }
    func setStarredArtist(id: String, starred: Bool) async throws {
        _ = try await call(starred ? "star.view" : "unstar.view", [("artistId", id)])
    }
    /// OpenSubsonic structured lyrics; nil when server has none.
    func lyricsBySongId(_ id: String) async -> LyricsResult? {
        guard let p = try? await call("getLyricsBySongId.view", [("id", id)]),
              let first = p.lyricsList?.structuredLyrics?.first,
              let lines = first.line, !lines.isEmpty else { return nil }
        if first.synced == true {
            let mapped = lines.compactMap { l -> LyricLine? in
                guard let start = l.start else { return nil }
                return LyricLine(time: Double(start) / 1000.0, text: l.value ?? "")
            }.sorted { $0.time < $1.time }
            if !mapped.isEmpty {
                return LyricsResult(lines: mapped, plain: nil, source: "Server")
            }
        }
        let plain = lines.compactMap(\.value).joined(separator: "\n")
        return plain.isEmpty ? nil : LyricsResult(lines: [], plain: plain, source: "Server")
    }
}
