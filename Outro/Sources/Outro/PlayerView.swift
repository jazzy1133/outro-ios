import SwiftUI
import AVKit

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(red: 0.91, green: 0.69, blue: 0.29, alpha: 1)
        view.activeTintColor = UIColor(red: 0.91, green: 0.69, blue: 0.29, alpha: 1)
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct MiniPlayer: View {
    var namespace: Namespace.ID
    var open: () -> Void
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
                Button {
                    haptic(); app.player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                        .frame(width: 40, height: 44)
                }
                .buttonStyle(PressScaleStyle())
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Palette.elevated.opacity(0.97))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Palette.brass.opacity(0.22), lineWidth: 1)
                    // progress hairline
                    VStack {
                        Spacer()
                        GeometryReader { geo in
                            Capsule().fill(Palette.brass)
                                .frame(width: geo.size.width * progress, height: 2.5)
                        }
                        .frame(height: 2.5)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 3)
                    }
                }
            )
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
        ZStack {
            LinearGradient(colors: [Palette.surface, Palette.midnight],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if let song = app.player.current {
                ScrollView {
                    VStack(spacing: 20) {
                        Artwork(coverArt: song.coverArt, size: 330, corner: 24)
                            .matchedGeometryEffect(id: "hero-art", in: namespace)
                            .scaleEffect(app.player.isPlaying || reduceMotion ? 1 : 0.94)
                            .animation(.spring(response: 0.5, dampingFraction: 0.85),
                                       value: app.player.isPlaying)
                            .padding(.top, 26)
                        VStack(spacing: 5) {
                            MarqueeText(text: song.title, font: .outro(24, weight: .heavy))
                            Text(song.artist ?? "Unknown artist")
                                .font(.outro(16, weight: .semibold))
                                .foregroundStyle(Palette.brass).lineLimit(1)
                            if let album = song.album {
                                Text(album).font(.outro(13))
                                    .foregroundStyle(Palette.textSecondary).lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 30)
                        .id(song.id)
                        .transition(.opacity.combined(with: .offset(y: 8)))

                        waveform(song: song)
                            .padding(.horizontal, 30)

                        transport
                        actions(song: song)
                        if showLyrics {
                            LyricsView(song: song)
                                .frame(height: 430)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .padding(.horizontal, 14)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                        Color.clear.frame(height: 30)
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
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.surface)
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
                            .frame(width: (geo.size.width - CGFloat(bars - 1) * 3) / CGFloat(bars),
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
        HStack(spacing: 30) {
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
        HStack(spacing: 26) {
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
        HStack(spacing: 26) {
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

struct QueueView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.editMode) var editMode
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(app.player.queue.enumerated()), id: \.offset) { i, song in
                    Button {
                        haptic(); app.player.jump(to: i)
                    } label: {
                        HStack(spacing: 12) {
                            if i == app.player.index {
                                EQBars(playing: app.player.isPlaying)
                            } else {
                                Text("\(i + 1)").font(.outro(13))
                                    .foregroundStyle(Palette.textSecondary)
                                    .frame(width: 16)
                            }
                            Artwork(coverArt: song.coverArt, size: 46, corner: 9)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title)
                                    .font(.outro(15, weight: i == app.player.index ? .bold : .semibold))
                                    .foregroundStyle(i == app.player.index
                                                     ? Palette.brass : Palette.textPrimary)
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
                    .buttonStyle(.plain)
                    .listRowBackground(i == app.player.index ? Palette.card : Palette.surface)
                    .listRowSeparatorTint(Palette.card)
                    .swipeActions(edge: .leading) {
                        Button {
                            app.player.playNext(song); haptic()
                        } label: { Label("Play next", systemImage: "play.fill") }
                        .tint(Palette.violet)
                    }
                }
                .onMove { app.player.moveInQueue(from: $0, to: $1) }
                .onDelete { app.player.removeFromQueue(at: $0) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.surface)
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
        }
    }
}
