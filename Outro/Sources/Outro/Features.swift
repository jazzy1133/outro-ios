import SwiftUI

func byteString(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

// MARK: - Downloads

struct DownloadsView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var downloads = DownloadManager.shared
    @ObservedObject var settings = AppSettings.shared
    var body: some View {
        Group {
            if downloads.records.isEmpty && downloads.progress.isEmpty {
                EmptyState(icon: "arrow.down.circle", title: "No downloads yet",
                           message: "Played songs download automatically. Long-press any song to download it now.")
            } else {
                List {
                    Section {
                        LabeledContent("Downloaded", value: "\(downloads.records.count) songs")
                        LabeledContent("Storage", value: byteString(downloads.totalBytes))
                        if downloads.records.values.contains(where: { !$0.manual }) {
                            Button("Remove auto-downloads", role: .destructive) {
                                downloads.deleteAllAuto(); haptic()
                            }
                        }
                    }
                    Section("Songs") {
                        ForEach(downloads.sortedRecords) { record in
                            Button {
                                let songs = downloads.sortedRecords.map(\.song)
                                if let i = songs.firstIndex(where: { $0.id == record.id }) {
                                    haptic(); app.player.play(songs: songs, startAt: i)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Artwork(coverArt: record.song.coverArt, size: 52, corner: 10)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(record.song.title)
                                            .font(.outro(16, weight: .semibold))
                                            .foregroundStyle(Palette.textPrimary).lineLimit(1)
                                        Text("\(record.song.artist ?? "") · \(byteString(record.bytes))\(record.manual ? " · manual" : "")")
                                            .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.down.circle.fill")
                                        .foregroundStyle(Palette.brass)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Palette.midnight)
                            .listRowSeparatorTint(Palette.card)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    downloads.delete(record.id); haptic()
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                    if !downloads.progress.isEmpty {
                        Section("Downloading") {
                            ForEach(Array(downloads.progress.keys), id: \.self) { id in
                                HStack {
                                    ProgressView().tint(Palette.brass)
                                    Text("Downloading…").font(.outro(14))
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                .listRowBackground(Palette.midnight)
                            }
                        }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .contentMargins(.bottom, 130, for: .scrollContent)
            }
        }
        .background(Palette.midnight)
        .navigationTitle("Downloaded")
    }
}

// MARK: - Add to playlist

struct AddToPlaylistSheet: View {
    var songs: [Song]
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var playlists: [Playlist] = []
    @State private var newName = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section("New playlist") {
                    HStack {
                        TextField("Playlist name", text: $newName)
                            .font(.outro(16)).foregroundStyle(Palette.textPrimary)
                        Button("Create") { Task { await create() } }
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                            .foregroundStyle(Palette.brass)
                    }
                    .listRowBackground(Palette.card)
                }
                Section("Add to") {
                    ForEach(playlists) { pl in
                        Button {
                            Task { await add(to: pl) }
                        } label: {
                            HStack(spacing: 12) {
                                Artwork(coverArt: pl.coverArt, size: 48, corner: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name).font(.outro(16, weight: .semibold))
                                        .foregroundStyle(Palette.textPrimary)
                                    Text("\(pl.songCount ?? 0) songs").font(.outro(12))
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle").foregroundStyle(Palette.brass)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Palette.midnight)
                        .listRowSeparatorTint(Palette.card)
                    }
                }
                if let error {
                    Text(error).font(.outro(13)).foregroundStyle(.red.opacity(0.9))
                        .listRowBackground(Palette.midnight)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .background(Palette.midnight)
            .navigationTitle(songs.count == 1 ? "Add to Playlist" : "Add \(songs.count) Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { playlists = (try? await app.client?.playlists()) ?? [] }
        }
        .presentationBackground(Palette.midnight)
    }

    private func create() async {
        busy = true
        do {
            _ = try await app.client?.createPlaylist(
                name: newName.trimmingCharacters(in: .whitespaces),
                songIds: songs.map(\.id))
            haptic(.medium); dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        busy = false
    }
    private func add(to pl: Playlist) async {
        busy = true
        do {
            try await app.client?.addToPlaylist(playlistId: pl.id, songIds: songs.map(\.id))
            haptic(.medium); dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        busy = false
    }
}

// MARK: - Smart mixes / stations

struct Mix: Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var icon: String
    var color: Color
    var load: (SubsonicClient) async throws -> [Song]
}

struct MixesView: View {
    @EnvironmentObject var app: AppState
    @State private var playingId: String?
    @State private var error: String?

    private var mixes: [Mix] {
        [
            Mix(id: "favorites", title: "Favorites Mix", subtitle: "Your loved songs, shuffled",
                icon: "heart.fill", color: Palette.brass) { client in
                (try await client.starred().song ?? []).shuffled()
            },
            Mix(id: "discover", title: "Discover Mix", subtitle: "Random corners of your library",
                icon: "sparkles", color: Palette.violet) { client in
                try await client.randomSongs(size: 60)
            },
            Mix(id: "recent", title: "Fresh Mix", subtitle: "From recently added albums",
                icon: "clock.arrow.circlepath", color: Palette.brassDim) { client in
                let albums = try await client.albumList(type: "newest", size: 12)
                var songs: [Song] = []
                for album in albums.prefix(6) {
                    if let full = try? await client.album(id: album.id) {
                        songs += full.song ?? []
                    }
                }
                return songs.shuffled()
            },
            Mix(id: "heavy", title: "Heavy Rotation Mix", subtitle: "What you play most",
                icon: "flame.fill", color: Palette.violet) { client in
                let albums = try await client.albumList(type: "frequent", size: 12)
                var songs: [Song] = []
                for album in albums.prefix(6) {
                    if let full = try? await client.album(id: album.id) {
                        songs += full.song ?? []
                    }
                }
                return songs.shuffled()
            },
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForEach(mixes) { mix in
                    Button {
                        Task { await play(mix) }
                    } label: {
                        HStack(spacing: 16) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(LinearGradient(colors: [mix.color, mix.color.opacity(0.55)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 64, height: 64)
                                Image(systemName: mix.icon)
                                    .font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mix.title).font(.outro(18, weight: .heavy))
                                    .foregroundStyle(Palette.textPrimary)
                                Text(mix.subtitle).font(.outro(13))
                                    .foregroundStyle(Palette.textSecondary)
                            }
                            Spacer()
                            if playingId == mix.id {
                                ProgressView().tint(Palette.brass)
                            } else {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 34)).foregroundStyle(Palette.brass)
                            }
                        }
                        .padding(16)
                        .background(Palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .disabled(playingId != nil)
                }
                if let error {
                    Text(error).font(.outro(13)).foregroundStyle(.red.opacity(0.9))
                }
                Color.clear.frame(height: 130)
            }
            .padding(18)
        }
        .background(Palette.midnight)
        .navigationTitle("Mixes")
    }

    private func play(_ mix: Mix) async {
        guard let client = app.client else { return }
        playingId = mix.id; error = nil
        do {
            let songs = try await mix.load(client)
            if songs.isEmpty {
                error = "Nothing to play in \(mix.title) yet."
            } else {
                haptic(.medium)
                app.player.play(songs: songs, shuffled: true)
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        playingId = nil
    }
}

// MARK: - Radio

struct RadioView: View {
    @EnvironmentObject var app: AppState
    @State private var stations: [RadioStation] = []
    var body: some View {
        Loadable { stations = try await app.client?.radioStations() ?? [] } content: {
            if stations.isEmpty {
                EmptyState(icon: "antenna.radiowaves.left.and.right", title: "No stations yet",
                           message: "Add internet radio stations in Navidrome and they will show up here.")
            } else {
                List(stations) { station in
                    Button {
                        haptic(.medium); app.player.playRadio(station)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 52, height: 52)
                                .background(Palette.violet)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Text(station.name).font(.outro(16, weight: .semibold))
                                .foregroundStyle(Palette.textPrimary)
                            Spacer()
                            Image(systemName: "play.fill").foregroundStyle(Palette.brass)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Palette.midnight)
                    .listRowSeparatorTint(Palette.card)
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .contentMargins(.bottom, 130, for: .scrollContent)
            }
        }
        .navigationTitle("Radio")
    }
}

// MARK: - Stats

struct StatsView: View {
    @ObservedObject var stats = PlayStats.shared
    @EnvironmentObject var app: AppState
    var body: some View {
        Group {
            if stats.totalPlays == 0 {
                EmptyState(icon: "chart.bar.fill", title: "No stats yet",
                           message: "Plays on this phone will build your stats here.")
            } else {
                List {
                    Section {
                        HStack(spacing: 14) {
                            statCard("\(stats.totalPlays)", "plays")
                            statCard("\(stats.totalMinutes)", "minutes")
                            statCard("\(stats.entries.count)", "songs")
                        }
                        .listRowBackground(Palette.midnight)
                        .listRowSeparator(.hidden)
                    }
                    Section("Top Artists") {
                        ForEach(Array(stats.topArtists.prefix(8).enumerated()), id: \.offset) { i, a in
                            HStack {
                                Text("\(i + 1)").font(.outro(14, weight: .heavy))
                                    .foregroundStyle(Palette.brass).frame(width: 26)
                                Text(a.name).font(.outro(16, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary)
                                Spacer()
                                Text("\(a.plays) plays").font(.outro(13))
                                    .foregroundStyle(Palette.textSecondary)
                            }
                            .listRowBackground(Palette.midnight)
                            .listRowSeparatorTint(Palette.card)
                        }
                    }
                    Section("Top Songs") {
                        ForEach(Array(stats.topSongs.prefix(15).enumerated()), id: \.element.song.id) { i, e in
                            Button {
                                let songs = stats.topSongs.map(\.song)
                                haptic(); app.player.play(songs: songs, startAt: i)
                            } label: {
                                HStack(spacing: 12) {
                                    Text("\(i + 1)").font(.outro(14, weight: .heavy))
                                        .foregroundStyle(Palette.brass).frame(width: 26)
                                    Artwork(coverArt: e.song.coverArt, size: 48, corner: 10)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.song.title).font(.outro(15, weight: .semibold))
                                            .foregroundStyle(Palette.textPrimary).lineLimit(1)
                                        Text(e.song.artist ?? "").font(.outro(12))
                                            .foregroundStyle(Palette.textSecondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text("\(e.plays)×").font(.outro(13, weight: .bold))
                                        .foregroundStyle(Palette.brass)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Palette.midnight)
                            .listRowSeparatorTint(Palette.card)
                        }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .contentMargins(.bottom, 130, for: .scrollContent)
            }
        }
        .background(Palette.midnight)
        .navigationTitle("Stats")
    }
    private func statCard(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.outro(24, weight: .heavy)).foregroundStyle(Palette.brass)
            Text(label).font(.outro(12)).foregroundStyle(Palette.textSecondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Loved albums / artists

struct LovedView: View {
    @EnvironmentObject var app: AppState
    @State private var starred: StarredBox?
    var body: some View {
        Loadable { starred = try await app.client?.starred() } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let albums = starred?.album, !albums.isEmpty {
                        Text("Loved Albums").font(.outro(20, weight: .heavy))
                            .foregroundStyle(Palette.textPrimary)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16),
                                            GridItem(.flexible(), spacing: 16)], spacing: 18) {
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
                    }
                    if let artists = starred?.artist, !artists.isEmpty {
                        Text("Loved Artists").font(.outro(20, weight: .heavy))
                            .foregroundStyle(Palette.textPrimary)
                        ForEach(artists) { artist in
                            NavigationLink(value: artist) {
                                HStack(spacing: 12) {
                                    Artwork(coverArt: artist.coverArt, size: 52, corner: 26)
                                    Text(artist.name).font(.outro(16, weight: .semibold))
                                        .foregroundStyle(Palette.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if (starred?.album ?? []).isEmpty && (starred?.artist ?? []).isEmpty {
                        EmptyState(icon: "heart", title: "Nothing loved yet",
                                   message: "Heart an album or artist and it lands here.")
                    }
                    Color.clear.frame(height: 130)
                }
                .padding(18)
            }
        }
        .navigationTitle("Loved")
    }
}

// MARK: - Lyrics

struct LyricsView: View {
    var song: Song
    @EnvironmentObject var app: AppState
    @ObservedObject var settings = AppSettings.shared
    @State private var result: LyricsResult?
    @State private var loading = true
    @State private var showSearch = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Lyrics").font(.outro(20, weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                if result?.isSynced == true {
                    Menu {
                        Button("Earlier by 0.5s") { settings.lyricsOffset -= 0.5 }
                        Button("Later by 0.5s") { settings.lyricsOffset += 0.5 }
                        Button("Reset timing") { settings.lyricsOffset = 0 }
                    } label: {
                        Label(String(format: "%+.1fs", settings.lyricsOffset),
                              systemImage: "timer")
                            .font(.outro(13, weight: .semibold))
                            .foregroundStyle(Palette.brass)
                    }
                }
                Button {
                    showSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Palette.brass)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("Search lyrics manually")
            }
            .padding(.horizontal, 24).padding(.top, 18)
            if loading {
                SkeletonRows(count: 6)
            } else if let result, result.isSynced {
                syncedList(result)
            } else if let plain = result?.plain, !plain.isEmpty {
                ScrollView {
                    Text(plain).font(.outro(17))
                        .foregroundStyle(Palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(24)
                    Color.clear.frame(height: 60)
                }
            } else {
                EmptyState(icon: "text.quote", title: "No lyrics found",
                           message: "Search manually with the magnifier — LRCLIB may have them under a different title.")
            }
            if let source = result?.source {
                Text("Source: \(source)").font(.outro(11))
                    .foregroundStyle(Palette.textSecondary).padding(.bottom, 10)
            }
        }
        .background(Palette.midnight)
        .task(id: song.id) {
            loading = true
            result = await LyricsService.shared.lyrics(for: song, client: app.client)
            loading = false
        }
        .sheet(isPresented: $showSearch) {
            LyricsSearchSheet(song: song) { chosen in result = chosen }
                .environmentObject(app)
        }
    }

    private func syncedList(_ result: LyricsResult) -> some View {
        let now = app.player.elapsed + settings.lyricsOffset
        let currentIndex = result.lines.lastIndex { $0.time <= now } ?? -1
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 90)
                    ForEach(Array(result.lines.enumerated()), id: \.offset) { i, line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.outro(i == currentIndex ? 24 : 19,
                                         weight: i == currentIndex ? .heavy : .semibold))
                            .foregroundStyle(i == currentIndex
                                             ? Palette.textPrimary
                                             : Palette.textSecondary.opacity(
                                                abs(i - currentIndex) <= 1 ? 0.75 : 0.4))
                            .blur(radius: abs(i - currentIndex) > 2 ? 1.2 : 0)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(i)
                            .onTapGesture {
                                app.player.seek(to: max(0, line.time - settings.lyricsOffset))
                                haptic()
                            }
                    }
                    Color.clear.frame(height: 140)
                }
                .padding(.horizontal, 26)
            }
            .onChange(of: currentIndex) { _, i in
                guard i >= 0 else { return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) {
                    proxy.scrollTo(i, anchor: .center)
                }
            }
        }
    }
}

struct LyricsSearchSheet: View {
    var song: Song
    var onPick: (LyricsResult) -> Void
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State private var query: String
    @State private var results: [LrclibRecord] = []
    @State private var searching = false

    init(song: Song, onPick: @escaping (LyricsResult) -> Void) {
        self.song = song
        self.onPick = onPick
        _query = State(initialValue: "\(song.artist ?? "") \(song.title)")
    }

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    HStack { ProgressView().tint(Palette.brass); Text("Searching LRCLIB…") }
                        .listRowBackground(Palette.midnight)
                }
                ForEach(results) { rec in
                    Button {
                        if let result = LyricsService.shared.apply(rec, to: song) {
                            onPick(result); haptic(.medium); dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rec.trackName ?? "Unknown")
                                .font(.outro(16, weight: .semibold))
                                .foregroundStyle(Palette.textPrimary)
                            Text("\(rec.artistName ?? "") · \(rec.albumName ?? "")\(rec.syncedLyrics != nil ? " · synced" : "")")
                                .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Palette.midnight)
                    .listRowSeparatorTint(Palette.card)
                }
                if !searching && results.isEmpty {
                    EmptyState(icon: "text.quote", title: "Nothing found",
                               message: "Try fewer words.")
                        .listRowBackground(Palette.midnight)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .background(Palette.midnight)
            .navigationTitle("Find Lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Artist and title")
            .onSubmit(of: .search) { Task { await run() } }
            .task { await run() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationBackground(Palette.midnight)
    }
    private func run() async {
        searching = true
        results = await LyricsService.shared.search(query: query)
        searching = false
    }
}
