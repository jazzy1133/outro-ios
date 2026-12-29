import SwiftUI
import UniformTypeIdentifiers

// Settings, sorted into grouped sections with an icon chip on every row
// (neutral charcoal chips, accent-tinted glyphs — classic black, no
// rainbow). Search filters sections by keyword.

struct SettingIcon: View {
    var icon: String
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.brass)
            .frame(width: 32, height: 32)
            .background(Palette.elevated)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var downloads = DownloadManager.shared
    @ObservedObject var diagnostics = Diagnostics.shared
    @State private var query = ""
    @State private var bitrate = 0
    @State private var scrobbling = true
    @State private var confirmLogout = false
    @State private var exportURL: URL?
    @State private var showImporter = false
    @State private var importMessage: String?
    @State private var customColor = Color(hex: "E8B04B")

    private func matches(_ keywords: String) -> Bool {
        query.isEmpty || keywords.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        NavigationStack {
            Form {
                if matches("account server username sign out login") { accountSection }
                if matches("appearance accent color colour brass glass transparency grid theme") { appearanceSection }
                if matches("playback speed scrobble replaygain fade crossfade equalizer eq bitrate streaming quality") { playbackSection }
                if matches("downloads offline auto-download storage cap wifi") { downloadsSection }
                if matches("lyrics offset timing sync") { lyricsSection }
                if matches("library sort albums songs grid") { librarySection }
                if matches("storage artwork cache clear") { storageSection }
                if matches("backup export import settings") { backupSection }
                if matches("diagnostics api log debug") { diagnosticsSection }
                if matches("about version outro") { aboutSection }
                Section { Color.clear.frame(height: 110).listRowBackground(Palette.midnight) }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.midnight)
            .navigationTitle("Settings")
            .searchable(text: $query, prompt: "Search settings")
            .onAppear {
                bitrate = app.player.maxBitrate
                scrobbling = app.player.scrobbling
                customColor = Color(hex: settings.accentCustomHex)
            }
            .confirmationDialog("Sign out of Outro?", isPresented: $confirmLogout,
                                titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { app.logout() }
                Button("Cancel", role: .cancel) {}
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), settings.importData(data) {
                        importMessage = "Settings imported."
                        haptic(.medium)
                    } else {
                        importMessage = "That file wasn't an Outro settings export."
                    }
                case .failure:
                    importMessage = "Import cancelled."
                }
            }
        }
    }

    // MARK: Sections

    private var accountSection: some View {
        Section("Account") {
            LabeledContent {
                Text(app.credentials?.server ?? "—")
            } label: {
                Label { Text("Server") } icon: { SettingIcon(icon: "server.rack") }
            }
            LabeledContent {
                Text(app.credentials?.username ?? "—")
            } label: {
                Label { Text("Username") } icon: { SettingIcon(icon: "person.fill") }
            }
            Button(role: .destructive) { confirmLogout = true } label: {
                Label { Text("Sign out") } icon: { SettingIcon(icon: "rectangle.portrait.and.arrow.right") }
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            VStack(alignment: .leading, spacing: 12) {
                Label { Text("Accent colour") } icon: { SettingIcon(icon: "paintpalette.fill") }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                          spacing: 12) {
                    ForEach(Accents.all) { accent in
                        accentSwatch(id: accent.id, name: accent.name, color: accent.color)
                    }
                    accentSwatch(id: "custom", name: "Custom",
                                 color: Color(hex: settings.accentCustomHex))
                }
                if settings.accentId == "custom" {
                    ColorPicker(selection: $customColor, supportsOpacity: false) {
                        Label { Text("Custom colour") } icon: { SettingIcon(icon: "eyedropper") }
                    }
                    .onChange(of: customColor) { _, value in
                        settings.accentCustomHex = value.hexString
                    }
                }
                accentPreview
                Text("Brass is the default. The accent drives Play, progress, the active tab, waveform and hearts.")
                    .font(.outro(12)).foregroundStyle(Palette.textSecondary)
            }
            .padding(.vertical, 4)
            Toggle(isOn: $settings.glassEnabled) {
                Label { Text("Glass transparency") } icon: { SettingIcon(icon: "square.2.layers.3d") }
            }
            Toggle(isOn: $settings.hapticsEnabled) {
                Label { Text("Haptics") } icon: { SettingIcon(icon: "iphone.radiowaves.left.and.right") }
            }
            Picker(selection: $settings.gridColumns) {
                Text("Large").tag(2)
                Text("Compact").tag(3)
            } label: {
                Label { Text("Album grid") } icon: { SettingIcon(icon: "square.grid.2x2.fill") }
            }
        }
    }

    private func accentSwatch(id: String, name: String, color: Color) -> some View {
        let selected = settings.accentId == id
        return Button {
            settings.accentId = id
            haptic()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(color).frame(width: 44, height: 44)
                        .shadow(color: color.opacity(selected ? 0.55 : 0.2),
                                radius: selected ? 10 : 4, y: 3)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundStyle(color.onColor)
                    }
                }
                .overlay(Circle().strokeBorder(
                    selected ? Color.white.opacity(0.85) : Color.white.opacity(0.14),
                    lineWidth: selected ? 2 : 1))
                Text(name).font(.outro(11, weight: selected ? .bold : .regular))
                    .foregroundStyle(selected ? Palette.textPrimary : Palette.textSecondary)
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("\(name) accent\(selected ? ", selected" : "")")
    }

    /// Live preview: lit Play pill, progress, active tab in the accent.
    private var accentPreview: some View {
        HStack(spacing: 14) {
            Label("Play", systemImage: "play.fill")
                .font(.outro(14, weight: .bold)).foregroundStyle(Palette.onBrass)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .buttonStyle(LitButtonStyle(base: Palette.brass))
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(Palette.elevated).frame(height: 5)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Palette.brass).frame(width: 70, height: 5)
                    }
                HStack(spacing: 5) {
                    Image(systemName: "house.fill").foregroundStyle(Palette.brass)
                    Text("Home").font(.outro(12, weight: .bold))
                        .foregroundStyle(Palette.brass)
                    Image(systemName: "heart.fill").foregroundStyle(Palette.brass)
                        .padding(.leading, 8)
                }
                .font(.system(size: 13))
            }
            Spacer()
        }
        .padding(14)
        .glass(corner: 16)
    }

    private var playbackSection: some View {
        Section("Playback") {
            Picker(selection: Binding(
                get: { app.player.speed },
                set: { app.player.setSpeed($0) })) {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0] as [Float], id: \.self) { rate in
                    Text(String(format: "%.2g×", rate)).tag(rate)
                }
            } label: {
                Label { Text("Playback speed") } icon: { SettingIcon(icon: "gauge.with.needle") }
            }
            Picker(selection: $bitrate) {
                Text("Original quality").tag(0)
                Text("320 kbps").tag(320)
                Text("256 kbps").tag(256)
                Text("192 kbps").tag(192)
                Text("128 kbps").tag(128)
                Text("96 kbps").tag(96)
            } label: {
                Label { Text("Max streaming bitrate") } icon: { SettingIcon(icon: "antenna.radiowaves.left.and.right") }
            }
            .onChange(of: bitrate) { _, v in app.player.maxBitrate = v }
            Toggle(isOn: $scrobbling) {
                Label { Text("Scrobble plays to server") } icon: { SettingIcon(icon: "chart.line.uptrend.xyaxis") }
            }
            .onChange(of: scrobbling) { _, v in app.player.scrobbling = v }
            Picker(selection: $settings.replayGainMode) {
                Text("Off").tag("off")
                Text("Track").tag("track")
                Text("Album").tag("album")
            } label: {
                Label { Text("ReplayGain") } icon: { SettingIcon(icon: "speaker.wave.2.fill") }
            }
            Picker(selection: $settings.crossfadeSeconds) {
                Text("Off").tag(0.0)
                Text("2 seconds").tag(2.0)
                Text("4 seconds").tag(4.0)
                Text("6 seconds").tag(6.0)
            } label: {
                Label { Text("Fade transition") } icon: { SettingIcon(icon: "waveform") }
            }
            Picker(selection: $settings.eqPreset) {
                Text("Flat").tag("flat")
                Text("Bass boost").tag("bass")
                Text("Vocal").tag("vocal")
                Text("Treble").tag("treble")
                Text("Punjabi pop").tag("punjabi")
            } label: {
                Label { Text("Equalizer preset") } icon: { SettingIcon(icon: "slider.vertical.3") }
            }
            Text("Gapless playback is always on. EQ presets apply where the audio pipeline supports them; ReplayGain volume matching always applies.")
                .font(.outro(12)).foregroundStyle(Palette.textSecondary)
        }
    }

    private var downloadsSection: some View {
        Section("Downloads") {
            Toggle(isOn: $settings.offlineMode) {
                Label { Text("Offline mode") } icon: { SettingIcon(icon: "wifi.slash") }
            }
            Toggle(isOn: $settings.autoDownload) {
                Label { Text("Auto-download played songs") } icon: { SettingIcon(icon: "arrow.down.circle.fill") }
            }
            Toggle(isOn: $settings.autoDownloadWiFiOnly) {
                Label { Text("Auto-download on Wi-Fi only") } icon: { SettingIcon(icon: "wifi") }
            }
            .disabled(!settings.autoDownload)
            Picker(selection: $settings.downloadCapGB) {
                Text("1 GB").tag(1.0)
                Text("2 GB").tag(2.0)
                Text("5 GB").tag(5.0)
                Text("10 GB").tag(10.0)
                Text("20 GB").tag(20.0)
                Text("Unlimited").tag(0.0)
            } label: {
                Label { Text("Storage cap") } icon: { SettingIcon(icon: "internaldrive.fill") }
            }
            LabeledContent {
                Text("\(downloads.records.count) songs · \(byteString(downloads.totalBytes))")
            } label: {
                Label { Text("Downloaded") } icon: { SettingIcon(icon: "music.note.list") }
            }
            if downloads.records.values.contains(where: { !$0.manual }) {
                Button(role: .destructive) {
                    downloads.deleteAllAuto(); haptic()
                } label: {
                    Label { Text("Remove auto-downloads") } icon: { SettingIcon(icon: "trash") }
                }
            }
            Text("Manual downloads are never removed by the cap. Oldest auto-downloads go first. Offline mode plays downloads only.")
                .font(.outro(12)).foregroundStyle(Palette.textSecondary)
        }
    }

    private var lyricsSection: some View {
        Section("Lyrics") {
            Stepper(value: $settings.lyricsOffset, in: -5...5, step: 0.25) {
                Label {
                    Text("Timing offset  \(String(format: "%+.2fs", settings.lyricsOffset))")
                } icon: { SettingIcon(icon: "timer") }
            }
            LabeledContent {
                Text("Server, then LRCLIB")
            } label: {
                Label { Text("Lyrics source") } icon: { SettingIcon(icon: "quote.bubble.fill") }
            }
        }
    }

    private var librarySection: some View {
        Section("Library") {
            Picker(selection: $settings.albumSort) {
                Text("Name").tag("name")
                Text("Artist").tag("artist")
                Text("Year").tag("year")
                Text("Recently added").tag("recent")
            } label: {
                Label { Text("Album sort") } icon: { SettingIcon(icon: "square.stack.fill") }
            }
            Picker(selection: $settings.songSort) {
                Text("Title").tag("title")
                Text("Artist").tag("artist")
                Text("Album").tag("album")
                Text("Most played").tag("plays")
            } label: {
                Label { Text("Song sort") } icon: { SettingIcon(icon: "music.note") }
            }
        }
    }

    private var storageSection: some View {
        Section("Storage") {
            LabeledContent {
                Text(byteString(ArtworkCache.diskBytes()))
            } label: {
                Label { Text("Artwork cache") } icon: { SettingIcon(icon: "photo.fill") }
            }
            Button {
                ArtworkCache.clearDisk(); haptic()
            } label: {
                Label { Text("Clear artwork cache") } icon: { SettingIcon(icon: "trash") }
            }
        }
    }

    private var backupSection: some View {
        Section("Backup") {
            Button {
                if let data = settings.exportData() {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("outro-settings.json")
                    try? data.write(to: url)
                    exportURL = url
                }
            } label: {
                Label { Text("Export settings") } icon: { SettingIcon(icon: "square.and.arrow.up") }
            }
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label { Text("Share outro-settings.json") } icon: { SettingIcon(icon: "square.and.arrow.up.on.square") }
                }
            }
            Button { showImporter = true } label: {
                Label { Text("Import settings…") } icon: { SettingIcon(icon: "square.and.arrow.down") }
            }
            if let importMessage {
                Text(importMessage).font(.outro(12))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private var diagnosticsSection: some View {
        Section("Diagnostics") {
            if diagnostics.entries.isEmpty {
                Label { Text("No API calls yet this session.") } icon: { SettingIcon(icon: "stethoscope") }
                    .font(.outro(13)).foregroundStyle(Palette.textSecondary)
            }
            ForEach(Array(diagnostics.entries.prefix(12).enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent {
                Text("0.5.0")
            } label: {
                Label { Text("Version") } icon: { SettingIcon(icon: "info.circle.fill") }
            }
            Label {
                Text("Outro for iOS — companion to Outro for Android. No casting, no Party: system AirPlay does that job.")
                    .font(.outro(12)).foregroundStyle(Palette.textSecondary)
            } icon: { SettingIcon(icon: "music.note") }
        }
    }
}
