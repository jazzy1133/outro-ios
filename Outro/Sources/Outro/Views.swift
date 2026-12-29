import SwiftUI
import AVKit

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ZStack {
            Palette.midnight.ignoresSafeArea()
            if app.client == nil {
                LoginView()
            } else {
                MainTabs()
            }
        }
        .preferredColorScheme(.dark)
        .tint(Palette.brass)
    }
}

struct MainTabs: View {
    @EnvironmentObject var app: AppState
    @State private var showPlayer = false
    @Namespace private var heroNS

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house.fill") }
                LibraryView()
                    .tabItem { Label("Library", systemImage: "music.note.list") }
                SearchView()
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            }
            if app.player.current != nil {
                MiniPlayer(namespace: heroNS) { showPlayer = true }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 54)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86),
                   value: app.player.current?.id)
        .sheet(isPresented: $showPlayer) {
            PlayerView(namespace: heroNS)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.midnight)
        }
    }
}

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject var app: AppState
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 60)
                ZStack {
                    Circle().fill(LinearGradient(colors: [Palette.brass, Palette.violet],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 92, height: 92)
                        .shadow(color: Palette.brass.opacity(0.45), radius: 22, y: 8)
                    Image(systemName: "music.note")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(Palette.onBrass)
                }
                VStack(spacing: 6) {
                    Text("Outro").font(.outro(38, weight: .heavy))
                        .foregroundStyle(Palette.textPrimary)
                    Text("Your Navidrome library, beautifully.")
                        .font(.outro(15)).foregroundStyle(Palette.textSecondary)
                }
                VStack(spacing: 12) {
                    field("Server address", text: $server, icon: "server.rack",
                          keyboard: .URL, autocap: false)
                    field("Username", text: $username, icon: "person.fill", autocap: false)
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill").foregroundStyle(Palette.brass)
                        SecureField("Password", text: $password)
                            .font(.outro(16)).foregroundStyle(Palette.textPrimary)
                            .textContentType(.password)
                    }
                    .padding(15).background(Palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if let error {
                    Text(error).font(.outro(14)).foregroundStyle(.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                }
                Button {
                    Task { await connect() }
                } label: {
                    HStack(spacing: 10) {
                        if busy { ProgressView().tint(Palette.onBrass) }
                        Text(busy ? "Connecting…" : "Connect")
                            .font(.outro(17, weight: .bold))
                    }
                    .foregroundStyle(Palette.onBrass)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                }
                .buttonStyle(LitButtonStyle())
                .disabled(busy || server.isEmpty || username.isEmpty || password.isEmpty)
                .opacity(server.isEmpty || username.isEmpty || password.isEmpty ? 0.55 : 1)
                Text("Credentials stay on this phone, in the Keychain.")
                    .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 26)
        }
        .background(Palette.midnight)
    }

    private func field(_ title: String, text: Binding<String>, icon: String,
                       keyboard: UIKeyboardType = .default, autocap: Bool = true) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Palette.brass)
            TextField(title, text: text)
                .font(.outro(16)).foregroundStyle(Palette.textPrimary)
                .keyboardType(keyboard)
                .autocapitalization(autocap ? .sentences : .none)
                .autocorrectionDisabled(!autocap)
        }
        .padding(15).background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func connect() async {
        busy = true; error = nil
        let creds = Credentials(server: server, username: username, password: password)
        guard creds.baseURL != nil else {
            error = OutroError.badServer.errorDescription; busy = false; return
        }
        do {
            try await SubsonicClient(credentials: creds).ping()
            haptic(.medium)
            app.login(creds)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            haptic(.rigid)
        }
        busy = false
    }
}

// MARK: - Song row

struct SongRow: View {
    var song: Song
    var showArtwork = true
    @EnvironmentObject var app: AppState
    private var isCurrent: Bool { app.player.current?.id == song.id }

    var body: some View {
        HStack(spacing: 12) {
            if showArtwork { Artwork(coverArt: song.coverArt, size: 52, corner: 10) }
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.outro(16, weight: isCurrent ? .bold : .semibold))
                    .foregroundStyle(isCurrent ? Palette.brass : Palette.textPrimary)
                    .lineLimit(1)
                Text(song.artist ?? "Unknown artist")
                    .font(.outro(13)).foregroundStyle(Palette.textSecondary).lineLimit(1)
            }
            Spacer()
            if isCurrent {
                EQBars(playing: app.player.isPlaying)
            } else if song.isStarred {
                Image(systemName: "heart.fill").font(.system(size: 12))
                    .foregroundStyle(Palette.brass)
            }
            Text(timeString(song.durationSeconds))
                .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                .monospacedDigit()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .contextMenu {
            Button { app.player.playNext(song); haptic() } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button { app.player.addToQueue(song); haptic() } label: {
                Label("Add to queue", systemImage: "text.append")
            }
            Button {
                Task { try? await app.client?.setStarred(id: song.id, starred: !song.isStarred) }
            } label: {
                Label(song.isStarred ? "Remove from favorites" : "Add to favorites",
                      systemImage: song.isStarred ? "heart.slash" : "heart")
            }
        }
    }
}

struct SongList: View {
    var songs: [Song]
    var showArtwork = true
    @EnvironmentObject var app: AppState
    var body: some View {
        List {
            ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                Button {
                    haptic()
                    app.player.play(songs: songs, startAt: i)
                } label: { SongRow(song: song, showArtwork: showArtwork) }
                .buttonStyle(.plain)
                .listRowBackground(Palette.midnight)
                .listRowSeparatorTint(Palette.card)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button {
                        app.player.playNext(song); haptic(.medium)
                    } label: { Label("Play next", systemImage: "play.fill") }
                    .tint(Palette.violet)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button {
                        app.player.addToQueue(song); haptic(.medium)
                    } label: { Label("Queue", systemImage: "text.append") }
                    .tint(Palette.brassDim)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.midnight)
        .contentMargins(.bottom, 130, for: .scrollContent)
    }
}

struct PlayShuffleBar: View {
    var songs: [Song]
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 12) {
            Button {
                haptic(.medium); app.player.play(songs: songs)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .font(.outro(16, weight: .bold)).foregroundStyle(Palette.onBrass)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
            }
            .buttonStyle(LitButtonStyle(base: Palette.brass))
            Button {
                haptic(.medium); app.player.play(songs: songs, shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.outro(16, weight: .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
            }
            .buttonStyle(LitButtonStyle(base: Palette.violet))
        }
        .disabled(songs.isEmpty)
        .opacity(songs.isEmpty ? 0.5 : 1)
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @State private var recent: [Album] = []
    @State private var newest: [Album] = []
    @State private var frequent: [Album] = []
    @State private var discover: [Album] = []
    @State private var random: [Song] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if loading && recent.isEmpty {
                    SkeletonRows()
                } else if let error, recent.isEmpty {
                    ErrorState(message: error) { Task { await load() } }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            if let top = recent.first { topPick(top) }
                            rail("Recently Played", recent)
                            rail("Recently Added", newest)
                            rail("Most Played", frequent)
                            rail("Discover", discover)
                            if !random.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    sectionTitle("Shuffle the Library")
                                    ForEach(Array(random.prefix(8).enumerated()), id: \.element.id) { i, song in
                                        Button {
                                            haptic(); app.player.play(songs: random, startAt: i)
                                        } label: { SongRow(song: song) }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 18)
                            }
                            Color.clear.frame(height: 130)
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .background(Palette.midnight)
            .navigationTitle("Home")
            .refreshable { await load() }
            .task { if recent.isEmpty { await load() } }
            .navigationDestination(for: Album.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetail(artist: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.outro(21, weight: .heavy)).foregroundStyle(Palette.textPrimary)
    }

    private func topPick(_ album: Album) -> some View {
        ZStack(alignment: .bottomLeading) {
            Artwork(coverArt: album.coverArt, size: 362, corner: 22)
                .frame(maxWidth: .infinity)
            LinearGradient(colors: [.clear, .black.opacity(0.82)],
                           startPoint: .center, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text("TOP PICK").font(.outro(11, weight: .heavy)).tracking(2)
                    .foregroundStyle(Palette.brass)
                Text(album.name).font(.outro(24, weight: .heavy))
                    .foregroundStyle(.white).lineLimit(2)
                Text(album.artist ?? "").font(.outro(15)).foregroundStyle(.white.opacity(0.85))
                HStack(spacing: 10) {
                    Button {
                        Task {
                            if let full = try? await app.client?.album(id: album.id),
                               let songs = full.song {
                                app.player.play(songs: songs)
                            }
                        }
                        haptic(.medium)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.outro(15, weight: .bold)).foregroundStyle(Palette.onBrass)
                            .padding(.horizontal, 24).padding(.vertical, 11)
                    }
                    .buttonStyle(LitButtonStyle(base: Palette.brass))
                    NavigationLink(value: album) {
                        Text("Open").font(.outro(15, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 20).padding(.vertical, 11)
                            .background(.white.opacity(0.18))
                            .clipShape(Capsule())
                    }
                }
                .padding(.top, 8)
            }
            .padding(20)
        }
        .padding(.horizontal, 18)
    }

    private func rail(_ title: String, _ albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(title).padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink(value: album) {
                            VStack(alignment: .leading, spacing: 7) {
                                Artwork(coverArt: album.coverArt, size: 156, corner: 16)
                                Text(album.name).font(.outro(14, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary).lineLimit(1)
                                Text(album.artist ?? "").font(.outro(12))
                                    .foregroundStyle(Palette.textSecondary).lineLimit(1)
                            }
                            .frame(width: 156)
                        }
                        .buttonStyle(PressScaleStyle())
                    }
                }
                .padding(.horizontal, 18)
            }
        }
        .opacity(albums.isEmpty ? 0 : 1)
        .frame(height: albums.isEmpty ? 0 : nil)
    }

    private func load() async {
        guard let client = app.client else { return }
        loading = true
        do {
            async let r = client.albumList(type: "recent", size: 20)
            async let n = client.albumList(type: "newest", size: 20)
            async let f = client.albumList(type: "frequent", size: 20)
            async let d = client.albumList(type: "random", size: 20)
            async let s = client.randomSongs(size: 30)
            recent = try await r; newest = try await n
            frequent = try await f; discover = try await d
            random = (try? await s) ?? []
            error = nil
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }
}

// MARK: - Library

enum LibrarySection: String, CaseIterable, Identifiable {
    case playlists = "Playlists", favorites = "Favorites", artists = "Artists",
         albums = "Albums", songs = "Songs", genres = "Genres"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .playlists: return "music.note.list"
        case .favorites: return "heart.fill"
        case .artists: return "person.2.fill"
        case .albums: return "square.stack.fill"
        case .songs: return "music.note"
        case .genres: return "guitars.fill"
        }
    }
    var color: Color {
        switch self {
        case .favorites: return Palette.brass
        case .playlists, .artists: return Palette.violet
        default: return Palette.brassDim
        }
    }
}

struct LibraryView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(LibrarySection.allCases) { section in
                        NavigationLink(value: section) {
                            HStack(spacing: 14) {
                                Image(systemName: section.icon)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 38, height: 38)
                                    .background(section.color)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Text(section.rawValue)
                                    .font(.outro(18, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.textSecondary)
                            }
                            .padding(.vertical, 9).padding(.horizontal, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Palette.card).padding(.leading, 58)
                    }
                    Color.clear.frame(height: 130)
                }
                .padding(.horizontal, 18).padding(.top, 10)
            }
            .background(Palette.midnight)
            .navigationTitle("Library")
            .navigationDestination(for: LibrarySection.self) { section in
                switch section {
                case .playlists: PlaylistsView()
                case .favorites: FavoritesView()
                case .artists: ArtistsView()
                case .albums: AlbumsView()
                case .songs: SongsView()
                case .genres: GenresView()
                }
            }
            .navigationDestination(for: Album.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetail(artist: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
            .navigationDestination(for: Genre.self) { GenreDetail(genre: $0) }
        }
    }
}

// Generic loader wrapper
struct Loadable<Content: View>: View {
    var load: () async throws -> Void
    @ViewBuilder var content: () -> Content
    @State private var loading = true
    @State private var error: String?
    @State private var nonce = 0
    var body: some View {
        Group {
            if loading { SkeletonRows() }
            else if let error { ErrorState(message: error) { nonce += 1 } }
            else { content() }
        }
        .background(Palette.midnight)
        .task(id: nonce) {
            loading = true; error = nil
            do { try await load() }
            catch is CancellationError { return }
            catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
            loading = false
        }
    }
}

struct PlaylistsView: View {
    @EnvironmentObject var app: AppState
    @State private var playlists: [Playlist] = []
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            playlists = try await client.playlists() } content: {
            if playlists.isEmpty {
                EmptyState(icon: "music.note.list", title: "No playlists yet",
                           message: "Playlists from your server will show up here.")
            } else {
                List(playlists) { pl in
                    NavigationLink(value: pl) {
                        HStack(spacing: 12) {
                            Artwork(coverArt: pl.coverArt, size: 56, corner: 12)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(pl.name).font(.outro(16, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary)
                                Text("\(pl.songCount ?? 0) songs")
                                    .font(.outro(13)).foregroundStyle(Palette.textSecondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Palette.midnight)
                    .listRowSeparatorTint(Palette.card)
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .contentMargins(.bottom, 130, for: .scrollContent)
            }
        }
        .navigationTitle("Playlists")
    }
}

struct FavoritesView: View {
    @EnvironmentObject var app: AppState
    @State private var songs: [Song] = []
    var body: some View {
        Loadable { songs = try await app.client?.starred().song ?? [] } content: {
            if songs.isEmpty {
                EmptyState(icon: "heart", title: "No favorites yet",
                           message: "Tap the heart on any song and it lands here.")
            } else {
                VStack(spacing: 0) {
                    PlayShuffleBar(songs: songs).padding(18)
                    SongList(songs: songs)
                }
            }
        }
        .navigationTitle("Favorites")
    }
}

struct ArtistsView: View {
    @EnvironmentObject var app: AppState
    @State private var artists: [Artist] = []
    var body: some View {
        Loadable { artists = try await app.client?.artists() ?? [] } content: {
            List(artists) { artist in
                NavigationLink(value: artist) {
                    HStack(spacing: 12) {
                        Artwork(coverArt: artist.coverArt, size: 52, corner: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(artist.name).font(.outro(16, weight: .semibold))
                                .foregroundStyle(Palette.textPrimary)
                            Text("\(artist.albumCount ?? 0) albums")
                                .font(.outro(13)).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Palette.midnight)
                .listRowSeparatorTint(Palette.card)
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .contentMargins(.bottom, 130, for: .scrollContent)
        }
        .navigationTitle("Artists")
    }
}

struct AlbumsView: View {
    @EnvironmentObject var app: AppState
    @State private var albums: [Album] = []
    var body: some View {
        Loadable {
            albums = try await app.client?.albumList(type: "alphabeticalByName", size: 500) ?? []
        } content: {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16),
                                    GridItem(.flexible(), spacing: 16)], spacing: 20) {
                    ForEach(albums) { album in
                        NavigationLink(value: album) {
                            VStack(alignment: .leading, spacing: 7) {
                                Artwork(coverArt: album.coverArt, size: 164, corner: 16)
                                Text(album.name).font(.outro(14, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary).lineLimit(1)
                                Text(album.artist ?? "").font(.outro(12))
                                    .foregroundStyle(Palette.textSecondary).lineLimit(1)
                            }
                        }
                        .buttonStyle(PressScaleStyle())
                    }
                }
                .padding(18)
                Color.clear.frame(height: 130)
            }
        }
        .navigationTitle("Albums")
    }
}

struct SongsView: View {
    @EnvironmentObject var app: AppState
    @State private var songs: [Song] = []
    var body: some View {
        Loadable { songs = try await app.client?.randomSongs(size: 200) ?? [] } content: {
            VStack(spacing: 0) {
                PlayShuffleBar(songs: songs).padding(18)
                SongList(songs: songs)
            }
        }
        .navigationTitle("Songs")
    }
}

struct GenresView: View {
    @EnvironmentObject var app: AppState
    @State private var genres: [Genre] = []
    var body: some View {
        Loadable { genres = try await app.client?.genres() ?? [] } content: {
            List(genres) { genre in
                NavigationLink(value: genre) {
                    HStack {
                        Text(genre.value).font(.outro(16, weight: .semibold))
                            .foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Text("\(genre.songCount ?? 0) songs")
                            .font(.outro(13)).foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Palette.midnight)
                .listRowSeparatorTint(Palette.card)
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .contentMargins(.bottom, 130, for: .scrollContent)
        }
        .navigationTitle("Genres")
    }
}

struct GenreDetail: View {
    var genre: Genre
    @EnvironmentObject var app: AppState
    @State private var songs: [Song] = []
    var body: some View {
        Loadable { songs = try await app.client?.songsByGenre(genre.value) ?? [] } content: {
            VStack(spacing: 0) {
                PlayShuffleBar(songs: songs).padding(18)
                SongList(songs: songs)
            }
        }
        .navigationTitle(genre.value)
    }
}

// MARK: - Details

struct AlbumDetail: View {
    var album: Album
    @EnvironmentObject var app: AppState
    @State private var full: Album?
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            full = try await client.album(id: album.id) } content: {
            let songs = full?.song ?? []
            VStack(spacing: 0) {
                header(cover: album.coverArt, title: album.name,
                       subtitle: album.artist ?? "",
                       meta: "\(songs.isEmpty ? (album.songCount ?? 0) : songs.count) songs" + (album.year.map { " · \($0)" } ?? ""))
                PlayShuffleBar(songs: songs).padding(.horizontal, 18).padding(.bottom, 10)
                SongList(songs: songs, showArtwork: false)
            }
        }
        .navigationTitle(album.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistDetail: View {
    var playlist: Playlist
    @EnvironmentObject var app: AppState
    @State private var full: Playlist?
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            full = try await client.playlist(id: playlist.id) } content: {
            let songs = full?.entry ?? []
            VStack(spacing: 0) {
                header(cover: playlist.coverArt, title: playlist.name,
                       subtitle: "Playlist", meta: "\(songs.isEmpty ? (playlist.songCount ?? 0) : songs.count) songs")
                PlayShuffleBar(songs: songs).padding(.horizontal, 18).padding(.bottom, 10)
                SongList(songs: songs)
            }
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ArtistDetail: View {
    var artist: Artist
    @EnvironmentObject var app: AppState
    @State private var full: Artist?
    var body: some View {
        Loadable { full = try await app.client?.artist(id: artist.id) } content: {
            ScrollView {
                VStack(spacing: 18) {
                    header(cover: artist.coverArt, title: artist.name,
                           subtitle: "Artist",
                           meta: "\(full?.album?.count ?? artist.albumCount ?? 0) albums")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16),
                                        GridItem(.flexible(), spacing: 16)], spacing: 20) {
                        ForEach(full?.album ?? []) { album in
                            NavigationLink(value: album) {
                                VStack(alignment: .leading, spacing: 7) {
                                    Artwork(coverArt: album.coverArt, size: 164, corner: 16)
                                    Text(album.name).font(.outro(14, weight: .semibold))
                                        .foregroundStyle(Palette.textPrimary).lineLimit(1)
                                    Text(album.year.map(String.init) ?? "")
                                        .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                                }
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }
                    .padding(.horizontal, 18)
                    Color.clear.frame(height: 130)
                }
            }
        }
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

@ViewBuilder
func header(cover: String?, title: String, subtitle: String, meta: String) -> some View {
    VStack(spacing: 12) {
        Artwork(coverArt: cover, size: 220, corner: 20)
        VStack(spacing: 4) {
            Text(title).font(.outro(23, weight: .heavy))
                .foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.center).lineLimit(2)
            Text(subtitle).font(.outro(15, weight: .semibold)).foregroundStyle(Palette.brass)
            Text(meta).font(.outro(13)).foregroundStyle(Palette.textSecondary)
        }
        .padding(.horizontal, 24)
    }
    .padding(.top, 14).padding(.bottom, 16)
    .frame(maxWidth: .infinity)
}

// MARK: - Search

struct SearchView: View {
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var results: SearchBox?
    @State private var searching = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if query.isEmpty {
                    EmptyState(icon: "magnifyingglass", title: "Search your library",
                               message: "Songs, albums and artists on your server.")
                } else if searching && results == nil {
                    SkeletonRows()
                } else if let error {
                    ErrorState(message: error) { Task { await run() } }
                } else if let results {
                    List {
                        if let songs = results.song, !songs.isEmpty {
                            Section("Songs") {
                                ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                                    Button {
                                        haptic(); app.player.play(songs: songs, startAt: i)
                                    } label: { SongRow(song: song) }
                                    .buttonStyle(.plain)
                                    .listRowBackground(Palette.midnight)
                                    .listRowSeparatorTint(Palette.card)
                                }
                            }
                        }
                        if let albums = results.album, !albums.isEmpty {
                            Section("Albums") {
                                ForEach(albums) { album in
                                    NavigationLink(value: album) {
                                        HStack(spacing: 12) {
                                            Artwork(coverArt: album.coverArt, size: 52, corner: 10)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(album.name).font(.outro(16, weight: .semibold))
                                                    .foregroundStyle(Palette.textPrimary)
                                                Text(album.artist ?? "").font(.outro(13))
                                                    .foregroundStyle(Palette.textSecondary)
                                            }
                                        }
                                    }
                                    .listRowBackground(Palette.midnight)
                                    .listRowSeparatorTint(Palette.card)
                                }
                            }
                        }
                        if let artists = results.artist, !artists.isEmpty {
                            Section("Artists") {
                                ForEach(artists) { artist in
                                    NavigationLink(value: artist) {
                                        HStack(spacing: 12) {
                                            Artwork(coverArt: artist.coverArt, size: 52, corner: 26)
                                            Text(artist.name).font(.outro(16, weight: .semibold))
                                                .foregroundStyle(Palette.textPrimary)
                                        }
                                    }
                                    .listRowBackground(Palette.midnight)
                                    .listRowSeparatorTint(Palette.card)
                                }
                            }
                        }
                        if (results.song ?? []).isEmpty && (results.album ?? []).isEmpty
                            && (results.artist ?? []).isEmpty {
                            EmptyState(icon: "music.note", title: "Nothing found",
                                       message: "No matches for “\(query)”.")
                                .listRowBackground(Palette.midnight)
                        }
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                    .contentMargins(.bottom, 130, for: .scrollContent)
                }
            }
            .background(Palette.midnight)
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Songs, albums, artists")
            .onChange(of: query) { _, _ in
                Task {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    await run()
                }
            }
            .navigationDestination(for: Album.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetail(artist: $0) }
        }
    }

    private func run() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { results = nil; return }
        searching = true; error = nil
        do {
            let found = try await app.client?.search(q)
            if q == query.trimmingCharacters(in: .whitespaces) { results = found }
        }
        catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        searching = false
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @State private var bitrate = 0
    @State private var scrobbling = true
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Server", value: app.credentials?.server ?? "—")
                    LabeledContent("Username", value: app.credentials?.username ?? "—")
                    Button("Sign out", role: .destructive) { confirmLogout = true }
                }
                Section("Streaming") {
                    Picker("Max bitrate", selection: $bitrate) {
                        Text("Original quality").tag(0)
                        Text("320 kbps").tag(320)
                        Text("256 kbps").tag(256)
                        Text("192 kbps").tag(192)
                        Text("128 kbps").tag(128)
                        Text("96 kbps").tag(96)
                    }
                    .onChange(of: bitrate) { _, v in app.player.maxBitrate = v }
                    Text("Applies to songs started after the change. Lower bitrates transcode on the server — handy on cellular.")
                        .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                }
                Section("Playback") {
                    Toggle("Scrobble plays to server", isOn: $scrobbling)
                        .onChange(of: scrobbling) { _, v in app.player.scrobbling = v }
                    LabeledContent("Speed", value: String(format: "%.2g×", app.player.speed))
                }
                Section("About") {
                    LabeledContent("Version", value: "0.2")
                    Text("Outro for iOS — companion to Outro for Android. No casting, no Party: system AirPlay does that job.")
                        .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                }
                Section { Color.clear.frame(height: 110).listRowBackground(Palette.midnight) }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.midnight)
            .navigationTitle("Settings")
            .onAppear {
                bitrate = app.player.maxBitrate
                scrobbling = app.player.scrobbling
            }
            .confirmationDialog("Sign out of Outro?", isPresented: $confirmLogout,
                                titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { app.logout() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
