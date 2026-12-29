import SwiftUI
import AVKit
import UniformTypeIdentifiers

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var settings = AppSettings.shared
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
        .onAppear { configureTabBar() }
        .onChange(of: settings.glassEnabled) { _, _ in configureTabBar() }
    }
}

/// Translucent glass tab bar over classic black (solid under Reduce
/// Transparency / glass off).
func configureTabBar() {
    let appearance = UITabBarAppearance()
    let glass = (UserDefaults.standard.object(forKey: "glassEnabled") as? Bool ?? true)
        && !UIAccessibility.isReduceTransparencyEnabled
    if glass {
        appearance.configureWithDefaultBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        appearance.backgroundColor = UIColor.black.withAlphaComponent(0.35)
    } else {
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0.043, green: 0.043, blue: 0.043, alpha: 1)
    }
    appearance.shadowColor = UIColor.white.withAlphaComponent(0.10)
    UITabBar.appearance().standardAppearance = appearance
    UITabBar.appearance().scrollEdgeAppearance = appearance
}

struct MainTabs: View {
    @EnvironmentObject var app: AppState
    @State private var showPlayer = false
    @State private var showQueue = false
    @Namespace private var heroNS

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView {
                HomeView().miniPlayerClearance(app.player.current != nil)
                    .tabItem { Label("Home", systemImage: "house.fill") }
                LibraryView().miniPlayerClearance(app.player.current != nil)
                    .tabItem { Label("Library", systemImage: "music.note.list") }
                SearchView().miniPlayerClearance(app.player.current != nil)
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                SettingsView().miniPlayerClearance(app.player.current != nil)
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            }
            if app.player.current != nil {
                MiniPlayer(namespace: heroNS, open: { showPlayer = true },
                           openQueue: { showQueue = true })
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
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
    }
}

extension View {
    /// Reserve scroll room under the floating mini-player so last rows /
    /// rail titles can always scroll clear of it (all tabs, pushed
    /// destinations included via safe-area propagation).
    func miniPlayerClearance(_ playing: Bool) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: playing ? 82 : 0)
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
                    Circle().fill(LinearGradient(colors: [Palette.brass, Palette.brassDim],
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
    @ObservedObject var downloads = DownloadManager.shared
    @State private var showAddToPlaylist = false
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
            if downloads.isDownloaded(song.id) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 13))
                    .foregroundStyle(Palette.brass)
                    .accessibilityLabel("Downloaded")
            } else if downloads.isDownloading(song.id) {
                ProgressView().tint(Palette.brass).scaleEffect(0.75)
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
            Button { showAddToPlaylist = true } label: {
                Label("Add to playlist…", systemImage: "music.note.list")
            }
            if downloads.isDownloaded(song.id) {
                Button(role: .destructive) { downloads.delete(song.id) } label: {
                    Label("Remove download", systemImage: "trash")
                }
            } else {
                Button { downloads.download(song, manual: true); haptic() } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
            }
            Button {
                Task {
                    if let similar = try? await app.client?.similarSongs(id: song.id),
                       !similar.isEmpty {
                        app.player.play(songs: [song] + similar)
                    }
                }
                haptic(.medium)
            } label: {
                Label("Start song radio", systemImage: "antenna.radiowaves.left.and.right")
            }
            if let albumId = song.albumId {
                NavigationLink {
                    AlbumDetail(album: Album(id: albumId, name: song.album ?? "Album"))
                } label: { Label("Go to album", systemImage: "square.stack") }
            }
            if let artistId = song.artistId {
                NavigationLink {
                    ArtistDetail(artist: Artist(id: artistId, name: song.artist ?? "Artist"))
                } label: { Label("Go to artist", systemImage: "person") }
            }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistSheet(songs: [song]).environmentObject(app)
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
                    .tint(Palette.elevated)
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
        .contentMargins(.bottom, 28, for: .scrollContent)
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
            .buttonStyle(LitButtonStyle(base: Palette.elevated))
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
    @ObservedObject var homeSettings = AppSettings.shared
    @ObservedObject var downloads = DownloadManager.shared

    var body: some View {
        NavigationStack {
            Group {
                if homeSettings.offlineMode {
                    offlineHome
                } else if loading && recent.isEmpty {
                    SkeletonRows()
                } else if let error, recent.isEmpty {
                    ErrorState(message: error) { Task { await load() } }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            if let top = recent.first { topPick(top) }
                            continueListening
                            pinnedRail
                            rail("Recently Played", recent)
                            rail("Recently Added", newest)
                            rail("Heavy Rotation", frequent)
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
                            Color.clear.frame(height: 28)
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .background(Palette.midnight)
            .navigationTitle("Home")
            .refreshable { await load() }
            .task { if recent.isEmpty && !homeSettings.offlineMode { await load() } }
            .navigationDestination(for: Album.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetail(artist: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
        }
    }

    private var offlineHome: some View {
        let songs = downloads.sortedRecords.map(\.song)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "wifi.slash").foregroundStyle(Palette.brass)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Offline mode").font(.outro(17, weight: .bold))
                            .foregroundStyle(Palette.textPrimary)
                        Text("Playing from downloads only. Turn it off in Settings to stream.")
                            .font(.outro(13)).foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .glass(corner: 18)
                if songs.isEmpty {
                    EmptyState(icon: "arrow.down.circle", title: "No downloads yet",
                               message: "Download songs while online and they will be here offline.")
                } else {
                    PlayShuffleBar(songs: songs)
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                        Button {
                            haptic(); app.player.play(songs: songs, startAt: i)
                        } label: { SongRow(song: song) }
                        .buttonStyle(.plain)
                    }
                }
                Color.clear.frame(height: 28)
            }
            .padding(18)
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

    @ObservedObject var stats = PlayStats.shared
    @ObservedObject var settings = AppSettings.shared
    @ViewBuilder private var continueListening: some View {
        let entries = stats.recentlyPlayed.prefix(8)
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Continue Listening")
                ForEach(Array(entries.enumerated()), id: \.element.song.id) { i, e in
                    Button {
                        let songs = stats.recentlyPlayed.map(\.song)
                        haptic(); app.player.play(songs: songs, startAt: i)
                    } label: { SongRow(song: e.song) }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
    }
    @ViewBuilder private var pinnedRail: some View {
        let pinned = (recent + newest + frequent + discover)
            .filter { settings.isPinned($0.id) }
        if !pinned.isEmpty { rail("Pinned", Array(Dictionary(
            pinned.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values)) }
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
    case playlists = "Playlists", favorites = "Favorites", loved = "Loved",
         artists = "Artists", albums = "Albums", recentlyAdded = "Recently Added",
         songs = "Songs",
         genres = "Genres", downloads = "Downloaded", mixes = "Mixes",
         radio = "Radio", stats = "Stats"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .playlists: return "music.note.list"
        case .favorites: return "heart.fill"
        case .artists: return "person.2.fill"
        case .albums: return "square.stack.fill"
        case .recentlyAdded: return "clock.arrow.circlepath"
        case .songs: return "music.note"
        case .genres: return "guitars.fill"
        case .loved: return "heart.circle.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .mixes: return "sparkles"
        case .radio: return "antenna.radiowaves.left.and.right"
        case .stats: return "chart.bar.fill"
        }
    }
    var color: Color {
        // Classic black: neutral chips, accent only for Favorites.
        switch self {
        case .favorites, .loved: return Palette.brass
        default: return Palette.elevated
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
                    Color.clear.frame(height: 28)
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
                case .recentlyAdded: RecentlyAddedView()
                case .songs: SongsView()
                case .genres: GenresView()
                case .loved: LovedView()
                case .downloads: DownloadsView()
                case .mixes: MixesView()
                case .radio: RadioView()
                case .stats: StatsView()
                }
            }
            .navigationDestination(for: Album.self) { AlbumDetail(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetail(artist: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
            .navigationDestination(for: Genre.self) { GenreDetail(genre: $0) }
        }
    }
}

// Generic loader wrapper. The loaded value is OWNED by Loadable and handed
// to content as a parameter. (0.4.0 bug: load closures mutated the parent
// view's @State through a captured struct copy from a non-isolated async
// context; the writes were lost, so album tracks / playlists / favorites
// rendered empty even though the same API calls worked from Home.)
struct Loadable<Value, Content: View>: View {
    var load: () async throws -> Value
    @ViewBuilder var content: (Value) -> Content
    @State private var value: Value?
    @State private var error: String?
    @State private var nonce = 0
    var body: some View {
        Group {
            if let value { content(value) }
            else if let error { ErrorState(message: error) { nonce += 1 } }
            else { SkeletonRows() }
        }
        .background(Palette.midnight)
        .refreshable { nonce += 1 }
        .task(id: nonce) {
            error = nil
            do { value = try await load() }
            catch is CancellationError { return }
            catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        }
    }
}

struct PlaylistsView: View {
    @EnvironmentObject var app: AppState
    @State private var filter = ""
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            return try await client.playlists() } content: { all in
            let playlists = filter.isEmpty ? all
                : all.filter { $0.name.localizedCaseInsensitiveContains(filter) }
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
                .contentMargins(.bottom, 28, for: .scrollContent)
            }
        }
        .navigationTitle("Playlists")
        .searchable(text: $filter, prompt: "Filter playlists")
    }
}

struct FavoritesView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            return try await client.starred().song ?? [] } content: { songs in
            if songs.isEmpty {
                EmptyState(icon: "heart", title: "No favorites yet",
                           message: "Tap the heart on any song and it lands here.")
            } else {
                VStack(spacing: 0) {
                    PlayShuffleBar(songs: songs).padding(18)
                    SongList(songs: songs)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            for song in songs {
                                DownloadManager.shared.download(song, manual: true)
                            }
                            haptic(.medium)
                        } label: { Image(systemName: "arrow.down.circle") }
                        .accessibilityLabel("Download all favorites")
                    }
                }
            }
        }
        .navigationTitle("Favorites")
    }
}

struct ArtistsView: View {
    @EnvironmentObject var app: AppState
    @State private var filter = ""
    var body: some View {
        Loadable { try await app.client?.artists() ?? [] } content: { all in
            let artists = filter.isEmpty ? all
                : all.filter { $0.name.localizedCaseInsensitiveContains(filter) }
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
            .contentMargins(.bottom, 28, for: .scrollContent)
        }
        .navigationTitle("Artists")
        .searchable(text: $filter, prompt: "Filter artists")
    }
}

struct AlbumsView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var settings = AppSettings.shared
    private func sorted(_ albums: [Album]) -> [Album] {
        switch settings.albumSort {
        case "artist": return albums.sorted { ($0.artist ?? "") < ($1.artist ?? "") }
        case "year": return albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        case "recent": return albums
        default: return albums.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
    var body: some View {
        Loadable {
            try await app.client?.albumList(
                type: settings.albumSort == "recent" ? "newest" : "alphabeticalByName",
                size: 500) ?? []
        } content: { albums in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16),
                                         count: settings.gridColumns), spacing: 20) {
                    ForEach(sorted(albums)) { album in
                        NavigationLink(value: album) {
                            VStack(alignment: .leading, spacing: 7) {
                                Artwork(coverArt: album.coverArt,
                                        size: settings.gridColumns == 3 ? 108 : 164, corner: 16)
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
                Color.clear.frame(height: 28)
            }
        }
        .navigationTitle("Albums")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $settings.albumSort) {
                        Text("Name").tag("name")
                        Text("Artist").tag("artist")
                        Text("Year").tag("year")
                        Text("Recently added").tag("recent")
                    }
                    Picker("Grid", selection: $settings.gridColumns) {
                        Text("Large").tag(2)
                        Text("Compact").tag(3)
                    }
                } label: { Image(systemName: "arrow.up.arrow.down.circle") }
                .accessibilityLabel("Sort and grid options")
            }
        }
    }
}

struct RecentlyAddedView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var settings = AppSettings.shared
    var body: some View {
        Loadable { try await app.client?.albumList(type: "newest", size: 100) ?? [] } content: { albums in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16),
                                         count: settings.gridColumns), spacing: 20) {
                    ForEach(albums) { album in
                        NavigationLink(value: album) {
                            VStack(alignment: .leading, spacing: 7) {
                                Artwork(coverArt: album.coverArt,
                                        size: settings.gridColumns == 3 ? 108 : 164, corner: 16)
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
                Color.clear.frame(height: 28)
            }
        }
        .navigationTitle("Recently Added")
    }
}

struct SongsView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var settings = AppSettings.shared
    private func sorted(_ songs: [Song]) -> [Song] {
        switch settings.songSort {
        case "artist": return songs.sorted { ($0.artist ?? "") < ($1.artist ?? "") }
        case "album": return songs.sorted { ($0.album ?? "") < ($1.album ?? "") }
        case "plays": return songs.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        default: return songs.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }
    var body: some View {
        Loadable { try await app.client?.randomSongs(size: 200) ?? [] } content: { songs in
            VStack(spacing: 0) {
                PlayShuffleBar(songs: sorted(songs)).padding(18)
                SongList(songs: sorted(songs))
            }
        }
        .navigationTitle("Songs")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $settings.songSort) {
                        Text("Title").tag("title")
                        Text("Artist").tag("artist")
                        Text("Album").tag("album")
                        Text("Most played").tag("plays")
                    }
                } label: { Image(systemName: "arrow.up.arrow.down.circle") }
                .accessibilityLabel("Sort options")
            }
        }
    }
}

struct GenresView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        Loadable { try await app.client?.genres() ?? [] } content: { genres in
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
            .contentMargins(.bottom, 28, for: .scrollContent)
        }
        .navigationTitle("Genres")
    }
}

struct GenreDetail: View {
    var genre: Genre
    @EnvironmentObject var app: AppState
    var body: some View {
        Loadable { try await app.client?.songsByGenre(genre.value) ?? [] } content: { songs in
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
    @ObservedObject var settings = AppSettings.shared
    @State private var showAdd = false
    @State private var starred: Bool?
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            return try await client.album(id: album.id) } content: { full in
            let songs = full.song ?? []
            VStack(spacing: 0) {
                header(cover: album.coverArt, title: album.name,
                       subtitle: album.artist ?? "",
                       meta: "\(songs.isEmpty ? (album.songCount ?? 0) : songs.count) songs" + (album.year.map { " · \($0)" } ?? ""))
                PlayShuffleBar(songs: songs).padding(.horizontal, 18).padding(.bottom, 10)
                SongList(songs: songs, showArtwork: false)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            for song in songs { DownloadManager.shared.download(song, manual: true) }
                            haptic(.medium)
                        } label: { Label("Download album", systemImage: "arrow.down.circle") }
                        Button { showAdd = true } label: {
                            Label("Add to playlist…", systemImage: "music.note.list")
                        }
                        Button {
                            Task {
                                if let first = songs.first,
                                   let similar = try? await app.client?.similarSongs(id: first.id),
                                   !similar.isEmpty {
                                    app.player.play(songs: songs + similar)
                                }
                            }
                            haptic(.medium)
                        } label: {
                            Label("Start album radio", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        Button {
                            let now = !(starred ?? (album.starred != nil))
                            starred = now
                            Task { try? await app.client?.setStarredAlbum(id: album.id, starred: now) }
                        } label: {
                            Label((starred ?? (album.starred != nil)) ? "Remove from Loved" : "Love album",
                                  systemImage: "heart")
                        }
                        Button { settings.togglePin(album.id); haptic() } label: {
                            Label(settings.isPinned(album.id) ? "Unpin from Home" : "Pin to Home",
                                  systemImage: "pin")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Album options")
                }
            }
            .sheet(isPresented: $showAdd) {
                AddToPlaylistSheet(songs: songs).environmentObject(app)
            }
        }
        .navigationTitle(album.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistDetail: View {
    var playlist: Playlist
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var songs: [Song]?
    @State private var showRename = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    var body: some View {
        Loadable { guard let client = app.client else { throw OutroError.network("Not connected.") }
            return try await client.playlist(id: playlist.id) } content: { full in
            let songs = self.songs ?? full.entry ?? []
            VStack(spacing: 0) {
                header(cover: playlist.coverArt, title: playlist.name,
                       subtitle: "Playlist", meta: "\(songs.count) songs")
                PlayShuffleBar(songs: songs).padding(.horizontal, 18).padding(.bottom, 10)
                List {
                    ForEach(Array(songs.enumerated()), id: \.offset) { i, song in
                        Button {
                            haptic(); app.player.play(songs: songs, startAt: i)
                        } label: { SongRow(song: song) }
                        .buttonStyle(.plain)
                        .listRowBackground(Palette.midnight)
                        .listRowSeparatorTint(Palette.card)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                Task {
                                    try? await app.client?.removeFromPlaylist(
                                        playlistId: playlist.id, indexes: [i])
                                    self.songs = songs.enumerated().filter { $0.offset != i }.map(\.element)
                                }
                                haptic()
                            } label: { Label("Remove", systemImage: "minus.circle") }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                app.player.playNext(song); haptic(.medium)
                            } label: { Label("Play next", systemImage: "play.fill") }
                            .tint(Palette.elevated)
                        }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .contentMargins(.bottom, 28, for: .scrollContent)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            for song in songs { DownloadManager.shared.download(song, manual: true) }
                            haptic(.medium)
                        } label: { Label("Download playlist", systemImage: "arrow.down.circle") }
                        Button { renameText = playlist.name; showRename = true } label: {
                            Label("Rename…", systemImage: "pencil")
                        }
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete playlist", systemImage: "trash")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Playlist options")
                }
            }
            .alert("Rename playlist", isPresented: $showRename) {
                TextField("Name", text: $renameText)
                Button("Save") {
                    Task { try? await app.client?.renamePlaylist(id: playlist.id, name: renameText) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete this playlist?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task {
                        try? await app.client?.deletePlaylist(id: playlist.id)
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ArtistDetail: View {
    var artist: Artist
    @EnvironmentObject var app: AppState
    @State private var starred: Bool?
    var body: some View {
        Loadable { () async throws -> (Artist?, [Song], ArtistInfo?) in
            let full = try await app.client?.artist(id: artist.id)
            let topSongs = (try? await app.client?.topSongs(artist: artist.name, count: 10)) ?? []
            let info = try? await app.client?.artistInfo(id: artist.id)
            return (full, topSongs, info)
        } content: { (full, topSongs, info) in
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
                    if !topSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Top Songs").font(.outro(20, weight: .heavy))
                                .foregroundStyle(Palette.textPrimary)
                            PlayShuffleBar(songs: topSongs)
                            ForEach(Array(topSongs.enumerated()), id: \.element.id) { i, song in
                                Button {
                                    haptic(); app.player.play(songs: topSongs, startAt: i)
                                } label: { SongRow(song: song) }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    if let bio = info?.biography, !bio.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("About").font(.outro(20, weight: .heavy))
                                .foregroundStyle(Palette.textPrimary)
                            Text(bio.replacingOccurrences(
                                    of: "<[^>]+>", with: "", options: .regularExpression))
                                .font(.outro(14)).foregroundStyle(Palette.textSecondary)
                        }
                        .padding(.horizontal, 18)
                    }
                    if let similar = info?.similarArtist, !similar.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Related Artists").font(.outro(20, weight: .heavy))
                                .foregroundStyle(Palette.textPrimary)
                                .padding(.horizontal, 18)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 16) {
                                    ForEach(similar) { other in
                                        NavigationLink(value: other) {
                                            VStack(spacing: 7) {
                                                Artwork(coverArt: other.coverArt, size: 92, corner: 46)
                                                Text(other.name).font(.outro(13, weight: .semibold))
                                                    .foregroundStyle(Palette.textPrimary)
                                                    .lineLimit(1).frame(width: 92)
                                            }
                                        }
                                        .buttonStyle(PressScaleStyle())
                                    }
                                }
                                .padding(.horizontal, 18)
                            }
                        }
                    }
                    Color.clear.frame(height: 28)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task {
                                if let top = try? await app.client?.topSongs(artist: artist.name),
                                   !top.isEmpty {
                                    app.player.play(songs: top.shuffled())
                                }
                            }
                            haptic(.medium)
                        } label: {
                            Label("Artist radio", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        Button {
                            for song in topSongs { DownloadManager.shared.download(song, manual: true) }
                            haptic(.medium)
                        } label: {
                            Label("Download top songs", systemImage: "arrow.down.circle")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Artist options")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let now = !(starred ?? (artist.starred != nil))
                        starred = now; haptic()
                        Task { try? await app.client?.setStarredArtist(id: artist.id, starred: now) }
                    } label: {
                        Image(systemName: (starred ?? (artist.starred != nil)) ? "heart.fill" : "heart")
                            .foregroundStyle(Palette.brass)
                    }
                    .accessibilityLabel("Love artist")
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
                    .contentMargins(.bottom, 28, for: .scrollContent)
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
