import SwiftUI
import AVKit

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .systemYellow
        view.activeTintColor = .systemYellow
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var player = SpikePlayer()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 72))
                            .foregroundStyle(.yellow)
                        Text("Outro Spike Tone").font(.title2.bold())
                        Text("Phase 0 — LiveContainer audio check")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    VStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { player.elapsed },
                                set: { player.seek(to: $0) }
                            ),
                            in: 0...player.duration
                        )
                        HStack {
                            Text(timeString(player.elapsed))
                            Spacer()
                            Text(timeString(player.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 28) {
                        Button { player.seek(to: 0) } label: {
                            Image(systemName: "backward.fill").font(.title)
                        }
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 72))
                        }
                        RoutePicker().frame(width: 44, height: 44)
                    }
                    .foregroundStyle(.yellow)

                    GroupBox("Tests") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("1. Play, then lock phone — audio must continue.")
                            Text("2. Lock screen shows title + controls; pause/play/seek work.")
                            Text("3. AirPlay button (right) lists your HomePod; audio routes.")
                            Text("4. Start download while playing, lock phone, reopen — must complete.")
                        }
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(spacing: 8) {
                        Button("Start download test") { player.startDownloadTest() }
                            .buttonStyle(.borderedProminent)
                        ProgressView(value: player.downloadProgress)
                        Text(player.downloadStatus).font(.footnote).foregroundStyle(.secondary)
                    }

                    GroupBox("Log") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(player.log.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.caption2.monospaced())
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if player.log.isEmpty {
                                Text("No events yet").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Outro Spike")
            .onAppear { player.setup() }
        }
        .preferredColorScheme(.dark)
    }

    private func timeString(_ seconds: Double) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
