import SwiftUI

// G42 home v5 (approved mock preview-home5-*): graphic mix covers (artist list INSIDE the square, no photos), station cards with
// overlapping round artist photos, "הושמעו לאחרונה" stays. Rule (user 17:30): square = song, circle = artist page.
// Uncompiled. Photo source = same piped channel search the app already uses (AviAPI.searchArtists); URLs cached in UserDefaults.

@MainActor final class AviArtistPhotos: ObservableObject {
    static let shared = AviArtistPhotos()
    @Published private(set) var urls: [String: URL] = {
        let d = UserDefaults.standard.dictionary(forKey: "aviArtistPhotoURLs") as? [String: String] ?? [:]
        return d.compactMapValues { URL(string: $0) } }()
    private var pending = Set<String>()
    func url(_ name: String) -> URL? { urls[name] }
    func load(_ name: String) {
        guard urls[name] == nil, pending.insert(name).inserted else { return }
        Task {
            if let a = await AviAPI.searchArtists(name).first, let u = a.avatar {
                let big = URL(string: u.absoluteString.replacingOccurrences(of: "=s176", with: "=s544")) ?? u
                urls[name] = big
                UserDefaults.standard.set(urls.mapValues { $0.absoluteString }, forKey: "aviArtistPhotoURLs")
            }
            pending.remove(name)
        }
    }
}

struct AviMixCover: View {
    let title: String; let artists: [String]; let hue: [Color]; var size: CGFloat = 170
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: hue, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(hue[0].opacity(0.55)).frame(width: size * 1.1).offset(x: size * 0.35, y: size * 0.45).blur(radius: 18)
            Circle().fill(.white.opacity(0.18)).frame(width: size * 0.8).offset(x: -size * 0.2, y: size * 0.55).blur(radius: 14)
            VStack(alignment: .leading, spacing: 4) {
                Text("במיוחד עבורך").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                Text(title).font(.system(size: size * 0.13, weight: .heavy)).foregroundStyle(.white).lineLimit(2)
                Spacer()
                Text(artists.prefix(4).joined(separator: " · ")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
            }.padding(12)
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct AviStationCard: View {
    let title: String; let artists: [String]; var size: CGFloat = 170
    @ObservedObject private var photos = AviArtistPhotos.shared
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.secondarySystemBackground))
            VStack(spacing: 10) {
                HStack(spacing: -size * 0.12) {
                    ForEach(Array(artists.prefix(3).enumerated()), id: \.offset) { i, n in
                        Cover(url: photos.url(n), size: size * 0.38, round: true)     // round = artist page
                            .overlay(Circle().stroke(Color(.secondarySystemBackground), lineWidth: 3)).zIndex(Double(3 - i))
                    }
                }
                Text(title).font(.system(size: 15, weight: .bold)).lineLimit(1)
            }.padding(10)
        }
        .frame(width: size, height: size)
        .onAppear { artists.prefix(3).forEach { photos.load($0) } }
    }
}

struct AviHomeMixes: View {
    @EnvironmentObject var m: AviModel
    var onOpen: ([AviTrack], String) -> Void
    private var topArtists: [String] {
        var c: [String: Int] = [:]; for t in m.lib.history.prefix(200) { c[t.artist, default: 0] += 1 }
        return c.sorted { $0.value > $1.value }.map { $0.key }
    }
    private struct Mix { var title: String; var query: String; var hue: [Color]; var artists: [String] }
    private var mixes: [Mix] {
        let top = topArtists
        return [Mix(title: "המושמעים ביותר שלך", query: top.first ?? "להיטים", hue: [Color(hex: 0xF28C28), Color(hex: 0xD9482E)], artists: Array(top.prefix(4))),
                Mix(title: "מיקס גלגלצ", query: "גלגלצ להיטים", hue: [Color(hex: 0x2E7BD9), Color(hex: 0x7A3AD9)], artists: ["עידן רייכל", "נועה קירל", "עומר אדם"]),
                Mix(title: "מיקס ים תיכוני", query: "מוזיקה פופ ים תיכונית", hue: [Color(hex: 0xC9892E), Color(hex: 0xD9482E)], artists: ["אייל גולן", "משה פרץ", "קובי פרץ"]),
                Mix(title: "מיקס גילוי", query: "שירים חדשים", hue: [Color(hex: 0x2EA86B), Color(hex: 0x2E7BD9)], artists: ["חדש עבורך"])]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            AviShelfHeader(title: "מיקסים בשבילך")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(mixes, id: \.title) { x in
                        Button { Task { let r = await AviAPI.search(x.query); onOpen(Array(r.filter { $0.dur > 60 && $0.dur < 600 }.prefix(30)), x.title) } } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                AviMixCover(title: x.title, artists: x.artists, hue: x.hue)
                                Text(x.title).font(.system(size: 14)).lineLimit(1).frame(width: 170, alignment: .leading)
                            }
                        }.buttonStyle(.aviPress)
                    }
                }.padding(.horizontal, 20)
            }
            if !topArtists.isEmpty {
                AviShelfHeader(title: "תחנות בשבילך")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(Array(topArtists.prefix(5)), id: \.self) { a in
                            Button { Task { let r = await AviAPI.search(a); onOpen(Array(r.filter { $0.dur > 60 && $0.dur < 600 }.prefix(30)), "תחנת \(a)") } } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    AviStationCard(title: "תחנת \(a)", artists: [a] + topArtists.filter { $0 != a }.prefix(2))
                                    Text("תחנת \(a)").font(.system(size: 14)).lineLimit(1).frame(width: 170, alignment: .leading)
                                }
                            }.buttonStyle(.aviPress)
                        }
                    }.padding(.horizontal, 20)
                }
            }
        }
    }
}
