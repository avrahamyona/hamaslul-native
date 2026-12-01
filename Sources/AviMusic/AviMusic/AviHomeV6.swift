import SwiftUI

// G44 home v6 stages 1-2 (approved mock preview-home6-*, user 19:38). Uncompiled, nothing device-verified.
// Sizes are the user's Apple Music screenshot sizes converted px/1.87 -> pt (ESTIMATE): big card 238x318 (3:4), station square 155,
// mood tile 209x87, gap 13, side margin 20, radius 13. Square image = song/album, circle = artist.
// Data here is only what the app has: listening history, liked songs, piped search. Rows that need more data come in later stages.

// P2: ten distinct gradients, so no colour repeats inside a row of up to 10 cards.
let aviRowPalette: [[Color]] = [
    [Color(hex: 0xF28C28), Color(hex: 0xD9482E)], [Color(hex: 0x2E7BD9), Color(hex: 0x7A3AD9)], [Color(hex: 0x1E9A9A), Color(hex: 0x46C28A)],
    [Color(hex: 0xF0476A), Color(hex: 0xFF9AA8)], [Color(hex: 0x6A2BFF), Color(hex: 0xFF7AA8)], [Color(hex: 0x2EA86B), Color(hex: 0x1E9A9A)],
    [Color(hex: 0xC9892E), Color(hex: 0xD9482E)], [Color(hex: 0x1F6FEB), Color(hex: 0x14B8A6)], [Color(hex: 0xC93A7A), Color(hex: 0x7A3AD9)],
    [Color(hex: 0xFFB000), Color(hex: 0xFF5A6E)]]
func aviRecolor(_ items: [AviShelfItem]) -> [AviShelfItem] {
    items.enumerated().map { i, it in
        var c = AviShelfItem(title: it.title, artists: it.artists, hue: aviRowPalette[i % aviRowPalette.count], query: it.query)
        c.tracks = it.tracks; c.kind = it.kind; return c
    }
}

enum AviItemKind { case mix, station, playlist }
struct AviShelfItem: Identifiable {
    var id: String { title + (query ?? "") }
    let title: String; let artists: [String]; let hue: [Color]; var query: String? = nil
    var tracks: [AviTrack]? = nil; var kind: AviItemKind = .mix
}

private func aviLoad(_ it: AviShelfItem) async -> [AviTrack] {
    if let t = it.tracks, !t.isEmpty { return t }
    guard let q = it.query else { return [] }
    let r = await AviAPI.search(q)
    return Array(r.filter { $0.dur > 60 && $0.dur < 600 }.prefix(30))
}

// Big 3:4 gradient card, big centred white title, artist list at the bottom (no Apple logo).
struct AviBigCard: View {
    let item: AviShelfItem
    @State private var drift = false   // G62: the gradient blobs drift continuously (user 00:08; OBSERVED on Apple's cards)
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        ZStack {
            LinearGradient(colors: item.hue, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(item.hue[0].opacity(0.55)).frame(width: 220)
                .offset(x: 80 + (drift && !reduce ? 34 : -34), y: 110 + (drift && !reduce ? -30 : 30)).blur(radius: 32)
                .animation(.easeInOut(duration: 14).repeatForever(autoreverses: true), value: drift)
            Circle().fill(.white.opacity(0.22)).frame(width: 170)
                .offset(x: -90 + (drift && !reduce ? -40 : 40), y: -110 + (drift && !reduce ? 26 : -26)).blur(radius: 28)
                .animation(.easeInOut(duration: 19).repeatForever(autoreverses: true), value: drift)
            VStack {
                Spacer()
                Text(item.title).font(.system(size: 36, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                Spacer()
                Text(item.artists.prefix(6).joined(separator: ", ") + (item.artists.count > 6 ? " ועוד" : ""))
                    .font(.system(size: 14)).foregroundStyle(.white.opacity(0.92)).lineLimit(3).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(14)
        }
        .frame(width: 238, height: 318).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onAppear { drift = true }
    }
}

// Station square: generic graphic (arrow fan) like Apple's radio tile, or an artist photo in a circle when it is built from one artist.
struct AviStationTile: View {
    let item: AviShelfItem
    @ObservedObject private var photos = AviArtistPhotos.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                LinearGradient(colors: item.hue, startPoint: .topLeading, endPoint: .bottomTrailing)
                Path { p in p.move(to: CGPoint(x: 155, y: 77)); p.addLine(to: CGPoint(x: 20, y: 0)); p.addLine(to: CGPoint(x: 20, y: 155)); p.closeSubpath() }
                    .fill(.white.opacity(0.16))
                if let a = item.artists.first, item.kind == .station {
                    Cover(url: photos.url(a), size: 74, round: true).overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 2))   // round = artist
                }
            }
            .frame(width: 155, height: 155).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(item.title).font(.system(size: 14)).lineLimit(1).frame(width: 155, alignment: .leading)
            Text("תחנת רדיו").font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 155, alignment: .leading)
        }
        .onAppear { if item.kind == .station, let a = item.artists.first { AviArtistPhotos.shared.load(a) } }
    }
}

// Opens a collection as a list (mix/playlist). Station cards do NOT use this: they start playing at once.
struct AviItemListPage: View {
    @EnvironmentObject var m: AviModel
    let item: AviShelfItem
    @State private var tracks: [AviTrack] = []
    @State private var loaded = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                AviBigCard(item: item).frame(maxWidth: .infinity)
                Button { if let f = tracks.first { m.play(f, in: tracks) } } label: {
                    Label("הפעלה", systemImage: "play.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).background(aviRed).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }.buttonStyle(.plain).disabled(tracks.isEmpty).padding(.horizontal, 20)
                if !loaded { ProgressView().frame(maxWidth: .infinity) }
                if loaded && tracks.isEmpty { Text("לא נמצאו שירים").foregroundStyle(.secondary).padding(20) }
                ForEach(tracks) { t in TrackRow(t: t, list: tracks).padding(.horizontal, 20) }
            }.padding(.bottom, 190)
        }
        .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
        .task { tracks = await aviLoad(item); loaded = true }
    }
}

// Shelf header arrow opens every item of the shelf as a vertical list (user 19:29).
struct AviShelfListPage: View {
    let title: String; let items: [AviShelfItem]
    var body: some View {
        List(items) { it in
            NavigationLink { AviItemListPage(item: it).aviZoomDestination(id: "mix-\(it.id)") } label: {
                HStack(spacing: 12) {
                    AviBigCard(item: it).scaleEffect(0.28).frame(width: 66, height: 89).aviZoomSource(id: "mix-\(it.id)")
                    VStack(alignment: .leading, spacing: 2) { Text(it.title).font(.system(size: 16, weight: .semibold)); Text(it.artists.prefix(3).joined(separator: ", ")).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }.listStyle(.plain).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

struct AviLinkHeader: View {
    let title: String; let items: [AviShelfItem]
    var body: some View {
        NavigationLink { AviShelfListPage(title: title, items: items) } label: {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 22, weight: .bold))
                Image(systemName: "chevron.forward").font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary)   // points outward in RTL
                Spacer()
            }.padding(.horizontal, 20).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct AviHomeShelves: View {
    enum Row { case topPicks, forYou, stations, moods }
    let row: Row          // each row is its own view in the hierarchy, so @EnvironmentObject resolves
    @EnvironmentObject var m: AviModel
    @State private var busy: String?
    private var top: [String] { AviTaste.topArtists(liked: m.lib.liked) }   // G48: listening + starred artists + starred songs
    private var mostPlayed: [AviTrack] {
        var c: [String: (AviTrack, Int)] = [:]; for t in m.lib.history { c[t.id] = (t, (c[t.id]?.1 ?? 0) + 1) }
        return c.values.sorted { $0.1 > $1.1 }.prefix(30).map { $0.0 }
    }
    private var topPicks: [AviShelfItem] {
        [AviShelfItem(title: "המושמעים ביותר שלך", artists: Array(top.prefix(8)), hue: [Color(hex: 0xF28C28), Color(hex: 0xD9482E)], tracks: mostPlayed),
         AviShelfItem(title: "מיקס ים תיכוני", artists: ["אייל גולן", "משה פרץ", "עומר אדם"], hue: [Color(hex: 0xC9892E), Color(hex: 0xD9482E)], query: "מוזיקה פופ ים תיכונית"),
         AviShelfItem(title: "מיקס גלגלצ", artists: ["עידן רייכל", "נועה קירל"], hue: [Color(hex: 0x2E7BD9), Color(hex: 0x7A3AD9)], query: "גלגלצ להיטים"),
         AviShelfItem(title: "מיקס מזרחי", artists: ["עומר אדם", "אייל גולן", "משה פרץ", "עדן בן זקן"], hue: aviRowPalette[3], query: "מוזיקה מזרחית להיטים"),
         AviShelfItem(title: "מיקס פופ ישראלי", artists: ["נועה קירל", "סטטיק ובן אל", "עדן חסון"], hue: aviRowPalette[4], query: "פופ ישראלי להיטים"),
         AviShelfItem(title: "מיקס רגוע", artists: ["שלומי שבת", "ליעד מאיר"], hue: aviRowPalette[5], query: "שירים רגועים"),
         AviShelfItem(title: "מיקס רוק", artists: ["שלמה ארצי", "אריק איינשטיין"], hue: aviRowPalette[6], query: "רוק ישראלי קלאסי"),
         AviShelfItem(title: "מיקס ריקודים", artists: ["עומר אדם", "נטע ברזילי"], hue: aviRowPalette[7], query: "שירי ריקודים ישראלים"),
         AviShelfItem(title: "מיקס כביש", artists: ["אייל גולן", "שרית חדד"], hue: aviRowPalette[8], query: "שירים לנסיעה"),
         AviShelfItem(title: "מיקס להיטי עבר", artists: ["זהבה בן", "עופר לוי"], hue: aviRowPalette[9], query: "להיטי עבר ישראליים")]
    }
    private var forYou: [AviShelfItem] {
        [AviShelfItem(title: "שירים אהובים", artists: Array(Set(m.lib.liked.map { $0.artist })).sorted().prefix(8).map { $0 }, hue: [Color(hex: 0x6A2BFF), Color(hex: 0xFF7AA8)], tracks: m.lib.liked),
         AviShelfItem(title: "שירי מוטיבציה", artists: ["שלומי שבת", "טל בן גיגי", "אייל גולן"], hue: [Color(hex: 0xFF3B1F), Color(hex: 0xFFB000)], query: "שירי מוטיבציה"),
         AviShelfItem(title: "שירים רגועים", artists: ["שלומי שבת", "ליעד מאיר"], hue: [Color(hex: 0x1E9A9A), Color(hex: 0x2E7BD9)], query: "שירים רגועים"),
         AviShelfItem(title: "שירים חדשים", artists: ["Zehavi", "נורי"], hue: [Color(hex: 0xF0476A), Color(hex: 0xFF9AA8)], query: "שירים חדשים 2026"),
         AviShelfItem(title: "שירי חתונה", artists: ["עומר אדם", "אייל גולן"], hue: aviRowPalette[5], query: "שירי חתונה ישראלים"),
         AviShelfItem(title: "שירי ילדות", artists: ["להקת הנוער"], hue: aviRowPalette[6], query: "שירי ילדות ישראלים"),
         AviShelfItem(title: "להיטי שנות ה-2000", artists: ["שרית חדד", "אייל גולן"], hue: aviRowPalette[7], query: "להיטי שנות ה-2000 ישראל"),
         AviShelfItem(title: "שירי חופש", artists: ["שלומי שבת"], hue: aviRowPalette[8], query: "שירי קיץ ישראלים"),
         AviShelfItem(title: "שירי אהבה", artists: ["עומר אדם", "עידן רייכל"], hue: aviRowPalette[9], query: "שירי אהבה ישראלים")]
    }
    private var stations: [AviShelfItem] {
        top.prefix(10).map { AviShelfItem(title: "תחנת \($0)", artists: [$0], hue: [Color(hex: 0xFF5A6E), Color(hex: 0xFF2D55)], query: $0, kind: .station) }
    }
    var body: some View {
        switch row {
        case .topPicks: bigRow("בחירות מובילות עבורך", topPicks)
        case .forYou: bigRow("פלייליסטים במיוחד עבורך", forYou)
        case .stations: stationsRow
        case .moods: moodsRow
        }
    }
    @ViewBuilder func bigRow(_ title: String, _ items: [AviShelfItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AviLinkHeader(title: title, items: items)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 13) { ForEach(aviRecolor(items)) { it in NavigationLink { AviItemListPage(item: it).aviZoomDestination(id: "mix-\(it.id)") } label: { AviBigCard(item: it).aviZoomSource(id: "mix-\(it.id)") }.buttonStyle(.aviPress) } }   // G61: card-to-page zoom
                    .padding(.horizontal, 20).scrollTargetLayout()
            }.scrollTargetBehavior(.viewAligned)
        }.aviFadeIn()
    }
    @ViewBuilder var stationsRow: some View {
        if !stations.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AviLinkHeader(title: "תחנות בשבילך", items: stations)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(stations) { it in
                            Button { Task { let l = await aviLoad(it); if let f = l.first { m.play(f, in: l) } else { m.flash("לא נמצאו שירים לתחנה") } } } label: { AviStationTile(item: it) }.buttonStyle(.aviPress)   // radio: plays at once
                        }
                    }.padding(.horizontal, 20)
                }
            }.aviFadeIn()
        }
    }
    var moodsRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("אווירה").font(.system(size: 22, weight: .bold)); Spacer() }.padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {      // horizontal scroll as in his video (default, he did not answer)
                HStack(spacing: 13) {
                    ForEach(Array(AviVibes.all.enumerated()), id: \.element.id) { i, v in
                        Button {
                            guard busy == nil else { return }; busy = v.name
                            Task { let l = await AviVibes.resolve(v); busy = nil
                                if let f = l.first { m.play(f, in: l.count > 1 ? l : nil) } else { m.flash("לא נמצאו שירים מאומתים לאווירה") } }
                        } label: {
                            HStack(spacing: 8) {
                                Text(v.name).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                                Spacer(minLength: 0)
                                if busy == v.name { ProgressView().tint(.white) } else { Image(systemName: "waveform").foregroundStyle(.white.opacity(0.9)) }
                            }
                            .padding(.horizontal, 16).frame(width: 209, height: 87)
                            .background(LinearGradient(colors: Self.vibeColors[i % Self.vibeColors.count], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }.buttonStyle(.aviPress)
                    }
                }.padding(.horizontal, 20)
            }
        }.aviFadeIn()
    }
    private static let vibeColors: [[Color]] = [[Color(hex: 0x1E9A9A), Color(hex: 0x46C28A)], [Color(hex: 0xE8602C), Color(hex: 0xF0476A)], [Color(hex: 0x2E7BD9), Color(hex: 0x6A2BFF)], [Color(hex: 0x7A3AD9), Color(hex: 0xC93A7A)], [Color(hex: 0x2EA86B), Color(hex: 0x1E9A9A)]]
}
