import SwiftUI
import UIKit

// Classic black (approved mock): true black, neutral grays, white text.
// The single accent defaults to brass and is user-pickable in
// Settings > Appearance; Palette.brass reads the stored choice so every
// lit button / progress / active tab / waveform follows it live.
struct AccentChoice: Identifiable {
    var id: String; var name: String; var hex: String
    var color: Color { Color(hex: hex) }
}
enum Accents {
    static let all: [AccentChoice] = [
        .init(id: "brass", name: "Brass", hex: "E8B04B"),
        .init(id: "silver", name: "Silver", hex: "E5E5E7"),
        .init(id: "amber", name: "Amber", hex: "F59E0B"),
        .init(id: "crimson", name: "Crimson", hex: "E11D48"),
        .init(id: "rose", name: "Rose", hex: "FB7185"),
        .init(id: "emerald", name: "Emerald", hex: "10B981"),
        .init(id: "teal", name: "Teal", hex: "14B8A6"),
        .init(id: "sapphire", name: "Sapphire", hex: "3B82F6"),
    ]
    static var currentHex: String {
        let d = UserDefaults.standard
        if d.string(forKey: "accentId") == "custom",
           let hex = d.string(forKey: "accentCustomHex"), !hex.isEmpty { return hex }
        let id = d.string(forKey: "accentId") ?? "brass"
        return all.first { $0.id == id }?.hex ?? "E8B04B"
    }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")))
            .scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
    /// Black or white, whichever has the higher WCAG contrast ratio
    /// against this colour (gamma-corrected relative luminance — a plain
    /// weighted sum misjudges saturated accents like Rose/Crimson).
    var onColor: Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ c: CGFloat) -> Double {
            let c = Double(c)
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        let vsBlack = (luminance + 0.05) / 0.05
        let vsWhite = 1.05 / (luminance + 0.05)
        return vsBlack >= vsWhite ? Color(red: 0.05, green: 0.04, blue: 0.02) : .white
    }
}

enum Palette {
    /// User accent (brass by default).
    static var brass: Color { Color(hex: Accents.currentHex) }
    static var brassDim: Color { brass.opacity(0.72) }
    static var onBrass: Color { brass.onColor }
    static let midnight = Color.black                       // 000000
    static let surface = Color(red: 0.086, green: 0.086, blue: 0.086)  // 161616
    static let card = Color(red: 0.110, green: 0.110, blue: 0.118)     // 1C1C1E
    static let elevated = Color(red: 0.173, green: 0.173, blue: 0.180) // 2C2C2E
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.596, green: 0.596, blue: 0.624) // 98989F
}

/// Glass material background: blur + translucent black + hairline edge.
/// Falls back to a solid surface under Reduce Transparency or when the
/// user turns glass off in Appearance.
struct GlassBackground: ViewModifier {
    var corner: CGFloat = 18
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @ObservedObject var settings = AppSettings.shared
    func body(content: Content) -> some View {
        content.background(
            ZStack {
                if reduceTransparency || !settings.glassEnabled {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(Palette.card)
                } else {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                }
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            }
        )
    }
}
extension View {
    func glass(corner: CGFloat = 18) -> some View { modifier(GlassBackground(corner: corner)) }
}

extension Font {
    static func outro(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .medium: name = "PlusJakartaSans-Medium"
        case .semibold: name = "PlusJakartaSans-SemiBold"
        case .bold: name = "PlusJakartaSans-Bold"
        case .heavy, .black: name = "PlusJakartaSans-ExtraBold"
        default: name = "PlusJakartaSans-Regular"
        }
        return .custom(name, size: size)
    }
}

func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    guard UserDefaults.standard.object(forKey: "hapticsEnabled") as? Bool ?? true else { return }
    UIImpactFeedbackGenerator(style: style).impactOccurred()
}

/// Lit hero button: gradient fill, top highlight, bottom edge, own-colour glow.
struct LitButtonStyle: ButtonStyle {
    var base: Color = Palette.brass
    var corner: CGFloat = 999
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(LinearGradient(colors: [base.opacity(1.15), base, base.opacity(0.82)],
                                             startPoint: .top, endPoint: .bottom))
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.38), .clear],
                                             startPoint: .top, endPoint: .center))
                        .padding(1)
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.55),
                                                               Color.black.opacity(0.28)],
                                                     startPoint: .top, endPoint: .bottom),
                                      lineWidth: 1)
                }
            )
            .shadow(color: base.opacity(configuration.isPressed ? 0.25 : 0.45),
                    radius: configuration.isPressed ? 6 : 14, y: 5)
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

extension View {
    /// Lit gradient pill background for non-button labels (previews).
    /// `.buttonStyle(LitButtonStyle())` on a Label renders NO background,
    /// which left on-accent text unreadable on dark glass.
    func litPill(base: Color = Palette.brass) -> some View {
        background(
            ZStack {
                Capsule().fill(LinearGradient(
                    colors: [base.opacity(1.15), base, base.opacity(0.82)],
                    startPoint: .top, endPoint: .bottom))
                Capsule().fill(LinearGradient(
                    colors: [Color.white.opacity(0.38), .clear],
                    startPoint: .top, endPoint: .center)).padding(1)
                Capsule().strokeBorder(LinearGradient(
                    colors: [Color.white.opacity(0.55), Color.black.opacity(0.28)],
                    startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        )
        .shadow(color: base.opacity(0.45), radius: 14, y: 5)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: configuration.isPressed)
    }
}

/// Artwork with in-memory cache keyed by cover-art id + size (auth params in
/// the URL rotate per session, so URL-keyed caching alone would miss).
final class ArtworkCache {
    static let shared = ArtworkCache()
    static var diskDir: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = caches.appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func diskBytes() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: diskDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) {
            $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
    static func clearDisk() {
        try? FileManager.default.removeItem(at: diskDir)
    }
    private let cache = NSCache<NSString, UIImage>()
    func image(id: String?, size: Int, client: SubsonicClient?) async -> UIImage? {
        guard let id, !id.isEmpty, let client,
              let url = client.coverArtURL(id: id, size: size) else { return nil }
        let key = "\(id)-\(size)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        // Disk cache so artwork shows offline / after relaunch.
        let file = Self.diskDir.appendingPathComponent("\(id)-\(size).jpg")
        if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
            cache.setObject(img, forKey: key)
            return img
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: key)
        try? data.write(to: file, options: .atomic)
        return img
    }
}

struct Artwork: View {
    var coverArt: String?
    var size: CGFloat
    var corner: CGFloat = 12
    @EnvironmentObject var app: AppState
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(colors: [Palette.elevated, Palette.card],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.32))
                    .foregroundStyle(Palette.brass.opacity(0.55))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        .task(id: coverArt) {
            image = await ArtworkCache.shared.image(
                id: coverArt, size: size > 160 ? 768 : 384, client: app.client)
        }
    }
}

/// Square artwork that fills the width it is offered (grid cells,
/// hero cards) instead of forcing a fixed size wider than its cell.
struct SquareArtwork: View {
    var coverArt: String?
    var corner: CGFloat = 16
    var body: some View {
        GeometryReader { geo in
            Artwork(coverArt: coverArt, size: geo.size.width, corner: corner)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Animated EQ bars for the now-playing row.
struct EQBars: View {
    var playing: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var phase = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(Palette.brass)
                    .frame(width: 3, height: barHeight(i))
            }
        }
        .frame(width: 16, height: 16, alignment: .bottom)
        .onAppear {
            guard playing, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.42).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
        .onChange(of: playing) { _, now in
            if now, !reduceMotion {
                withAnimation(.easeInOut(duration: 0.42).repeatForever(autoreverses: true)) { phase = true }
            } else {
                withAnimation(.default) { phase = false }
            }
        }
    }
    private func barHeight(_ i: Int) -> CGFloat {
        if !playing { return [6, 10, 7][i] }
        let lows: [CGFloat] = [5, 12, 7]
        let highs: [CGFloat] = [14, 6, 15]
        return phase ? highs[i] : lows[i]
    }
}

/// Single-line text that scrolls when too long; static under Reduce Motion.
struct MarqueeText: View {
    var text: String
    var font: Font
    var color: Color = Palette.textPrimary
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let overflow = textWidth - geo.size.width
            Text(text)
                .font(font).foregroundStyle(color)
                .lineLimit(1).fixedSize()
                .background(GeometryReader { t in
                    Color.clear.onAppear { textWidth = t.size.width }
                        .onChange(of: text) { _, _ in textWidth = t.size.width }
                })
                .offset(x: overflow > 0 ? offset : 0)
                .frame(width: geo.size.width, alignment: .leading)
                .clipped()
                .onChange(of: text) { _, _ in start(overflow: overflow) }
                .onChange(of: textWidth) { _, _ in start(overflow: overflow) }
                .onChange(of: geo.size.width) { _, _ in start(overflow: overflow) }
                .onAppear { start(overflow: overflow) }
        }
        .frame(height: 34)
    }
    private func start(overflow: CGFloat) {
        offset = 0
        guard overflow > 0, !reduceMotion else { return }
        let duration = Double(overflow) / 28.0 + 1.2
        withAnimation(.easeInOut(duration: duration).delay(1.2)
            .repeatForever(autoreverses: true)) { offset = -overflow }
    }
}

struct SkeletonRows: View {
    var count = 8
    @State private var dim = false
    var body: some View {
        VStack(spacing: 14) {
            ForEach(0..<count, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 10).fill(Palette.card)
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 7) {
                        RoundedRectangle(cornerRadius: 4).fill(Palette.card)
                            .frame(width: 170, height: 13)
                        RoundedRectangle(cornerRadius: 4).fill(Palette.card.opacity(0.7))
                            .frame(width: 110, height: 11)
                    }
                    Spacer()
                }
            }
        }
        .padding()
        .opacity(dim ? 0.45 : 0.9)
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true } }
    }
}

struct ErrorState: View {
    var message: String
    var retry: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40)).foregroundStyle(Palette.brass)
            Text(message).font(.outro(15)).foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
            Button("Try again") { haptic(); retry() }
                .font(.outro(15, weight: .bold)).foregroundStyle(Palette.onBrass)
                .padding(.horizontal, 22).padding(.vertical, 11)
                .buttonStyle(LitButtonStyle())
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyState: View {
    var icon: String
    var title: String
    var message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Palette.brass.opacity(0.8))
            Text(title).font(.outro(18, weight: .bold)).foregroundStyle(Palette.textPrimary)
            Text(message).font(.outro(14)).foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func timeString(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds)
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
}
