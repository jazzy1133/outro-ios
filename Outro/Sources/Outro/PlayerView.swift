import SwiftUI
import AVKit

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(Palette.brass)
        view.activeTintColor = UIColor(Palette.brass)
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = UIColor(Palette.brass)
        uiView.activeTintColor = UIColor(Palette.brass)
    }
}

struct MiniPlayer: View {
    var namespace: Namespace.ID
    var open: () -> Void
    var openQueue: () -> Void = {}
    @EnvironmentObject var app: AppState
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        if let song = app.player.current {
            HStack(spacing: 12) {
                Artwork(coverArt: song.coverArt, size: 48, corner: 10)
                    .matchedGeometryEffect(id: "hero-art", in: namespace)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.outro(15, weight: .bold))
                        .foregroundStyle(Palette.textPrimary).lineLimit(1)
                    Text(song.artist ?? "").font(.outro(12))
                        .foregroundStyle(Palette.textSecondary).lineLimit(1)
                }
                Spacer()
                if app.player.isBuffering {
                    ProgressView().tint(Palette.brass)
                }
                Button {
                    haptic(.medium); app.player.toggle()
                } label: {
                    Image(systemName: app.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(app.player.isPlaying ? "Pause" : "Play")
                Button {
                    haptic(); app.player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel("Next song")
                Button {
                    haptic(); openQueue()
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 36, height: 44)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel("Playing next")
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .glass(corner: 18)
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    Capsule().fill(Palette.brass)
                        .frame(width: geo.size.width * progress, height: 2.5)
                }
                .frame(height: 2.5)
                .padding(.horizontal, 14)
                .padding(.bottom, 3)
            }
            .contextMenu {
                Button { openQueue() } label: {
                    Label("Playing Next", systemImage: "list.bullet")
                }
                Button { app.player.toggle() } label: {
                    Label(app.player.isPlaying ? "Pause" : "Play",
                          systemImage: app.player.isPlaying ? "pause.fill" : "play.fill")
                }
                Button { app.player.next() } label: {
                    Label("Next song", systemImage: "forward.fill")
                }
                Button { app.player.toggleStarCurrent() } label: {
                    Label(song.isStarred ? "Remove from favorites" : "Add to favorites",
                          systemImage: song.isStarred ? "heart.slash" : "heart")
                }
            }
            .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
            .onTapGesture { haptic(); open() }
            .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                if value.translation.height < -30 { open() }
                else if value.translation.width < -50 { app.player.next() }
                else if value.translation.width > 50 { app.player.previous() }
            })
        }
    }
    private var progress: CGFloat {
        guard app.player.duration > 0 else { return 0 }
        return min(1, max(0, app.player.elapsed / app.player.duration))
    }
}

struct PlayerView: View {
    var namespace: Namespace.ID
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var showQueue = false
    @State private var scrubbing: Double?
    @State private var showLyrics = false
    @State private var showAddToPlaylist = false
    @State private var realPeaks: [CGFloat]?
    @ObservedObject var downloads = DownloadManager.shared

    var body: some View {
        NavigationStack {
        ZStack {
            Color.black.ignoresSafeArea()
            if let song = app.player.current {
                // Container-sized backdrop. A fixed 520pt artwork here
                // sized the whole ZStack to 520pt, overflowing every
                // iPhone width and clipping title/waveform/queue.
                GeometryReader { geo in
                    Artwork(coverArt: song.coverArt,
                            size: max(geo.size.width, geo.size.height), corner: 0)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                .blur(radius: 70)
                .opacity(0.38)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.6), value: song.id)
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.78)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
            if let song = app.player.current {
                GeometryReader { geo in
                let contentWidth = LayoutMath.playerContentWidth(
                    container: Double(geo.size.width))
                ScrollView {
                    VStack(spacing: 20) {
                        Artwork(coverArt: song.coverArt,
                                size: min(330, CGFloat(contentWidth) - 72), corner: 24)
                            .matchedGeometryEffect(id: "hero-art", in: namespace)
                            .scaleEffect(app.player.isPlaying || reduceMotion ? 1 : 0.94)
                            .animation(.spring(response: 0.5, dampingFraction: 0.85),
                                       value: app.player.isPlaying)
                            .padding(.top, 26)
                        VStack(spacing: 5) {
                            MarqueeText(text: song.title, font: .outro(24, weight: .heavy))
                            artistLink(song: song)
                            albumLink(song: song)
                        }
                        .frame(maxWidth: .infinity)
                        .id(song.id)
                        .transition(.opacity.combined(with: .offset(y: 8)))

                        waveform(song: song)

                        transport
                        actions(song: song)
                        nextPreview
                        if showLyrics {
                            LyricsView(song: song)
                                .frame(height: 430)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                        Color.clear.frame(height: 30)
                    }
                    .padding(.horizontal, 24)
                    .frame(width: CGFloat(contentWidth))
                    .frame(maxWidth: .infinity)
                }
                }
                .animation(.easeInOut(duration: 0.3), value: song.id)
                .animation(.spring(response: 0.5, dampingFraction: 0.88), value: showLyrics)
                .task(id: song.id) {
                    realPeaks = await WaveformPeaks.peaks(songId: song.id)
                }
            } else {
                EmptyState(icon: "music.note", title: "Nothing playing",
                           message: "Pick a song and it will show up here.")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: PlayerDestination.self) { dest in
            switch dest {
            case .artist(let artist): ArtistDetail(artist: artist)
            case .artistSongs(let name): ArtistSongsView(name: name)
            case .album(let album): AlbumDetail(album: album)
            }
        }
        .navigationDestination(for: Album.self) { AlbumDetail(album: $0) }
        .navigationDestination(for: Artist.self) { ArtistDetail(artist: $0) }
        .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
        }
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
        .alert("Playback problem", isPresented: Binding(
            get: { app.player.errorMessage != nil },
            set: { if !$0 { app.player.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(app.player.errorMessage ?? "")
        }
    }

    /// Artist name -> more songs by the FIRST credited artist.
    @ViewBuilder private func artistLink(song: Song) -> some View {
        if let full = song.artist, let first = song.firstArtistName {
            let dest: PlayerDestination = song.artistId.map {
                .artist(Artist(id: $0, name: first))
            } ?? .artistSongs(first)
            NavigationLink(value: dest) {
                HStack(spacing: 4) {
                    Text(full).font(.outro(16, weight: .semibold))
                        .foregroundStyle(Palette.brass).lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.brass.opacity(0.7))
                }
                .padding(.vertical, 3).padding(.horizontal, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("More songs by \(first)")
        } else {
            Text("Unknown artist").font(.outro(16, weight: .semibold))
                .foregroundStyle(Palette.brass).lineLimit(1)
        }
    }

    /// Album name -> album screen (playback keeps running).
    @ViewBuilder private func albumLink(song: Song) -> some View {
        if let album = song.album, let albumId = song.albumId {
            NavigationLink(value: PlayerDestination.album(
                Album(id: albumId, name: album))) {
                HStack(spacing: 4) {
                    Text(album).font(.outro(13))
                        .foregroundStyle(Palette.textSecondary).lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.textSecondary.opacity(0.7))
                }
                .padding(.vertical, 3).padding(.horizontal, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Open album \(album)")
        } else if let album = song.album {
            Text(album).font(.outro(13))
                .foregroundStyle(Palette.textSecondary).lineLimit(1)
        }
    }

    @ViewBuilder private var nextPreview: some View {
        if let next = app.player.nextSong {
            Button {
                haptic(); showQueue = true
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PLAYING NEXT")
                            .font(.outro(10, weight: .heavy)).tracking(1.6)
                            .foregroundStyle(Palette.brass)
                        Text(next.title).font(.outro(15, weight: .bold))
                            .foregroundStyle(Palette.textPrimary).lineLimit(1)
                        Text(next.artist ?? "").font(.outro(12))
                            .foregroundStyle(Palette.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Artwork(coverArt: next.coverArt, size: 44, corner: 9)
                    Image(systemName: "list.bullet")
                        .foregroundStyle(Palette.textSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glass(corner: 18)
            .accessibilityLabel("Playing next: \(next.title). Open queue.")
        }
    }

    private func waveform(song: Song) -> some View {
        let elapsed = scrubbing ?? app.player.elapsed
        let duration = max(app.player.duration, 1)
        return VStack(spacing: 8) {
            GeometryReader { geo in
                let bars = 48
                let heights = realPeaks ?? barHeights(seed: song.id, count: bars)
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<bars, id: \.self) { i in
                        let filled = Double(i) / Double(bars) <= elapsed / duration
                        Capsule()
                            .fill(filled ? Palette.brass : Palette.textSecondary.opacity(0.35))
                            .frame(width: CGFloat(LayoutMath.waveformBarWidth(width: Double(geo.size.width), bars: bars, spacing: 3)),
                                   height: heights[i])
                    }
                }
                .frame(height: 44)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = min(1, max(0, value.location.x / geo.size.width))
                        scrubbing = ratio * duration
                    }
                    .onEnded { value in
                        let ratio = min(1, max(0, value.location.x / geo.size.width))
                        app.player.seek(to: ratio * duration)
                        scrubbing = nil
                        haptic()
                    })
            }
            .frame(height: 44)
            HStack {
                Text(timeString(elapsed))
                Spacer()
                if app.player.isBuffering {
                    ProgressView().tint(Palette.brass).scaleEffect(0.8)
                    Spacer()
                }
                Text("-" + timeString(max(0, duration - elapsed)))
            }
            .font(.outro(12)).foregroundStyle(Palette.textSecondary).monospacedDigit()
        }
    }

    private func barHeights(seed: String, count: Int) -> [CGFloat] {
        var hash: UInt64 = 1469598103934665603
        for byte in seed.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return (0..<count).map { i in
            hash = hash &* 6364136223846793005 &+ 1442695040888963407
            let v = Double((hash >> 33) % 100) / 100.0
            let envelope = 0.55 + 0.45 * sin(Double(i) / Double(count) * .pi)
            return CGFloat(8 + v * 32 * envelope)
        }
    }

    private var transport: some View {
        HStack(spacing: 12) {
            Button {
                haptic(); app.player.toggleShuffle()
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(app.player.shuffleOn ? Palette.brass : Palette.textSecondary)
                    Circle().fill(app.player.shuffleOn ? Palette.brass : .clear)
                        .frame(width: 5, height: 5)
                }
                .frame(width: 44, height: 48)
            }
            .buttonStyle(PressScaleStyle())

            Button { haptic(); app.player.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(PressScaleStyle())

            Button {
                haptic(.medium); app.player.toggle()
            } label: {
                ZStack {
                    if app.player.isBuffering {
                        ProgressView().tint(Palette.onBrass)
                    } else {
                        Image(systemName: app.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 34, weight: .heavy))
                            .foregroundStyle(Palette.onBrass)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(x: app.player.isPlaying ? 0 : 3)
                    }
                }
                .frame(width: 82, height: 82)
            }
            .buttonStyle(LitButtonStyle(base: Palette.brass, corner: 41))

            Button { haptic(); app.player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(PressScaleStyle())

            Button {
                haptic(); app.player.cycleRepeat()
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: app.player.repeatMode == .one ? "repeat.1" : "repeat")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(app.player.repeatMode == .off
                                         ? Palette.textSecondary : Palette.brass)
                    Circle().fill(app.player.repeatMode == .off ? .clear : Palette.brass)
                        .frame(width: 5, height: 5)
                }
                .frame(width: 44, height: 48)
            }
            .buttonStyle(PressScaleStyle())
        }
    }

    @ViewBuilder private func actions(song: Song) -> some View {
        HStack(spacing: 20) {
            Button {
                haptic(.medium); app.player.toggleStarCurrent()
            } label: {
                Image(systemName: song.isStarred ? "heart.fill" : "heart")
                    .font(.system(size: 21))
                    .foregroundStyle(song.isStarred ? Palette.brass : Palette.textSecondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScaleStyle())

            Menu {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0] as [Float], id: \.self) { rate in
                    Button {
                        app.player.setSpeed(rate); haptic()
                    } label: {
                        if app.player.speed == rate {
                            Label(String(format: "%.2g×", rate), systemImage: "checkmark")
                        } else {
                            Text(String(format: "%.2g×", rate))
                        }
                    }
                }
            } label: {
                Text(String(format: "%.2g×", app.player.speed))
                    .font(.outro(15, weight: .bold))
                    .foregroundStyle(app.player.speed == 1 ? Palette.textSecondary : Palette.brass)
                    .frame(width: 52, height: 44)
            }

            RoutePicker().frame(width: 44, height: 44)

            Button {
                haptic(); showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Up next queue")
        }
        HStack(spacing: 20) {
            Button {
                haptic()
                withAnimation { showLyrics.toggle() }
            } label: {
                Image(systemName: "quote.bubble.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(showLyrics ? Palette.brass : Palette.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Lyrics")

            Button {
                haptic()
                if downloads.isDownloaded(song.id) {
                    downloads.delete(song.id)
                } else {
                    downloads.download(song, manual: true)
                }
            } label: {
                if downloads.isDownloading(song.id) {
                    ProgressView().tint(Palette.brass).frame(width: 44, height: 44)
                } else {
                    Image(systemName: downloads.isDownloaded(song.id)
                          ? "arrow.down.circle.fill" : "arrow.down.circle")
                        .font(.system(size: 21))
                        .foregroundStyle(downloads.isDownloaded(song.id)
                                         ? Palette.brass : Palette.textSecondary)
                        .frame(width: 44, height: 44)
                }
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(downloads.isDownloaded(song.id) ? "Remove download" : "Download song")

            Menu {
                Button("Off") { app.player.cancelSleep() }
                Button("End of track") { app.player.setSleepAtTrackEnd() }
                ForEach([5, 15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) minutes") { app.player.setSleep(minutes: m) }
                }
            } label: {
                Image(systemName: app.player.sleepMinutes > 0 || app.player.sleepAtTrackEnd
                      ? "moon.fill" : "moon")
                    .font(.system(size: 20))
                    .foregroundStyle(app.player.sleepMinutes > 0 || app.player.sleepAtTrackEnd
                                     ? Palette.brass : Palette.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Sleep timer")

            Menu {
                Button { showAddToPlaylist = true } label: {
                    Label("Add to playlist…", systemImage: "music.note.list")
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
                if let artist = song.artist {
                    Button {
                        Task {
                            if let top = try? await app.client?.topSongs(artist: artist),
                               !top.isEmpty {
                                app.player.play(songs: top)
                            }
                        }
                    } label: {
                        Label("More from \(artist)", systemImage: "person")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("More options")
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistSheet(songs: [song]).environmentObject(app)
        }
    }
}

/// Playing Next: Now Playing pinned on top, upcoming below with
/// finger drag reorder (Edit), swipe remove, clear, save as playlist.
struct QueueView: View {
    @EnvironmentObject var app: AppState
    @State private var showSave = false
    @State private var saveName = ""
    @State private var saveMessage: String?
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            List {
                if let current = app.player.current {
                    Section("Now Playing") {
                        queueRow(song: current, position: nil, isCurrent: true)
                            .listRowBackground(Color.white.opacity(0.06))
                    }
                }
                Section {
                    if app.player.upcoming.isEmpty {
                        Text(app.player.repeatMode == .all
                             ? "Queue repeats from the top."
                             : "Nothing queued after this song.")
                            .font(.outro(14)).foregroundStyle(Palette.textSecondary)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(Array(app.player.upcoming.enumerated()),
                                id: \.offset) { i, song in
                            Button {
                                haptic()
                                app.player.jump(to: app.player.index + 1 + i)
                            } label: {
                                queueRow(song: song, position: i + 1, isCurrent: false)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(Color.white.opacity(0.08))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    app.player.removeUpcoming(at: IndexSet(integer: i))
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
                        .onMove { app.player.moveUpcoming(from: $0, to: $1) }
                        .onDelete { app.player.removeUpcoming(at: $0) }
                    }
                } header: {
                    HStack {
                        Text("Playing Next")
                        Spacer()
                        if !app.player.upcoming.isEmpty {
                            Text("\(app.player.upcoming.count) songs · \(timeString(app.player.upcomingDuration))")
                                .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                                .textCase(nil)
                        }
                    }
                }
                if let saveMessage {
                    Section {
                        Text(saveMessage).font(.outro(13))
                            .foregroundStyle(Palette.brass)
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.black.opacity(0.25))
            .navigationTitle("Playing Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            saveName = "Queue \(Date().formatted(date: .abbreviated, time: .omitted))"
                            showSave = true
                        } label: {
                            Label("Save queue as playlist…", systemImage: "music.note.list")
                        }
                        .disabled(app.player.queue.isEmpty)
                        Button(role: .destructive) { confirmClear = true } label: {
                            Label("Clear Playing Next", systemImage: "trash")
                        }
                        .disabled(app.player.upcoming.isEmpty)
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Queue options")
                }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
            .alert("Save queue as playlist", isPresented: $showSave) {
                TextField("Playlist name", text: $saveName)
                Button("Save") {
                    Task {
                        let name = saveName.trimmingCharacters(in: .whitespaces)
                        guard !name.isEmpty else { return }
                        do {
                            _ = try await app.client?.createPlaylist(
                                name: name, songIds: app.player.queue.map(\.id))
                            saveMessage = "Saved “\(name)” to your playlists."
                            haptic(.medium)
                        } catch {
                            saveMessage = "Couldn't save: \(error.localizedDescription)"
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Clear Playing Next?", isPresented: $confirmClear,
                                titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    app.player.clearUpcoming(); haptic()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The current song keeps playing.")
            }
        }
    }

    private func queueRow(song: Song, position: Int?, isCurrent: Bool) -> some View {
        HStack(spacing: 12) {
            if isCurrent {
                EQBars(playing: app.player.isPlaying)
                    .frame(width: 16)
            } else if let position {
                Text("\(position)").font(.outro(13))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: 16)
            }
            Artwork(coverArt: song.coverArt, size: 46, corner: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.outro(15, weight: isCurrent ? .bold : .semibold))
                    .foregroundStyle(isCurrent ? Palette.brass : Palette.textPrimary)
                    .lineLimit(1)
                Text(song.artist ?? "").font(.outro(12))
                    .foregroundStyle(Palette.textSecondary).lineLimit(1)
            }
            Spacer()
            Text(timeString(song.durationSeconds))
                .font(.outro(12)).foregroundStyle(Palette.textSecondary)
                .monospacedDigit()
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}


enum PlayerDestination: Hashable {
    case artist(Artist)
    case artistSongs(String)
    case album(Album)
}

/// Fallback when a song carries no artistId: top songs by first artist.
struct ArtistSongsView: View {
    var name: String
    @EnvironmentObject var app: AppState
    var body: some View {
        Loadable { try await app.client?.topSongs(artist: name, count: 50) ?? [] }
        content: { songs in
            VStack(spacing: 0) {
                header(cover: songs.first?.coverArt, title: name,
                       subtitle: "Artist", meta: "\(songs.count) top songs")
                PlayShuffleBar(songs: songs)
                    .padding(.horizontal, 18).padding(.bottom, 10)
                SongList(songs: songs)
            }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
