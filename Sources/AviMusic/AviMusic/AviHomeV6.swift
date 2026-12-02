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

// G62 (user 00:08; OBSERVED on Apple's cards): the gradient blobs drift continuously. G72: extracted so the same
// living background runs on big cards, mood pills (item 5) and the listening-summary square (item 3).
// seed varies the rhythm so a row does not pulse in sync; scale shrinks the blobs for smaller tiles. Reduce Motion = static.
struct AviLivingBlobs: View {
    let hue: [Color]
    var seed: Int = 0
    var scale: CGFloat = 1
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        let d = drift && !reduce
        ZStack {
            Circle().fill(hue[0].opacity(0.55)).frame(width: 220 * scale)
                .offset(x: (80 + (d ? 34 : -34)) * scale, y: (110 + (d ? -30 : 30)) * scale).blur(radius: 32 * scale)
                .animation(.easeInOut(duration: 14 + Double(seed % 3) * 2.5).repeatForever(autoreverses: true), value: drift)
            Circle().fill(.white.opacity(0.22)).frame(width: 170 * scale)
                .offset(x: (-90 + (d ? -40 : 40)) * scale, y: (-110 + (d ? 26 : -26)) * scale).blur(radius: 28 * scale)
                .animation(.easeInOut(duration: 19 + Double(seed % 4) * 2).repeatForever(autoreverses: true), value: drift)
        }
        .onAppear { drift = true }
    }
}

// Big 3:4 gradient card, big centred white title, artist list at the bottom (no Apple logo).
// G78 (user approved 17:48, via main): tile images - a single-artist tile shows the artist's photo
// (AviArtistPhotos); a mood/genre tile gets a real cover from a ONE-TIME YouTube search (first result's
// i.ytimg.com thumbnail), cached per query in UserDefaults. Free, no accounts.
@MainActor final class AviTileArt: ObservableObject {
    static let shared = AviTileArt()
    @Published private(set) var urls: [String: URL] = {
        let d = UserDefaults.standard.dictionary(forKey: "aviTileArtV1") as? [String: String] ?? [:]
        return d.compactMapValues { URL(string: $0) } }()
    private var pending = Set<String>()
    func url(_ query: String?) -> URL? {
        guard let query, !query.isEmpty else { return nil }
        if let u = urls[query] { return u }
        guard pending.insert(query).inserted else { return nil }
        Task {
            if let t = await AviAPI.search(query).first {
                urls[query] = t.thumb
                UserDefaults.standard.set(urls.mapValues { $0.absoluteString }, forKey: "aviTileArtV1")
            }
            pending.remove(query)
        }
        return nil
    }
}

struct AviBigCard: View {
    let item: AviShelfItem
    @ObservedObject private var photos = AviArtistPhotos.shared
    @ObservedObject private var tileArt = AviTileArt.shared
    private var soloArtist: String? { item.artists.count == 1 ? item.artists[0] : nil }
    var body: some View {
        // G78 (approved q1): a tile with a search query (moods) shows the YouTube-search cover; a tile that IS
        // one artist (no query) shows the artist photo. Query first - a genre label is not an artist name.
        let art: URL? = tileArt.url(item.query) ?? soloArtist.flatMap { photos.url($0) }
        ZStack {
            LinearGradient(colors: item.hue, startPoint: .topLeading, endPoint: .bottomTrailing)
            AviLivingBlobs(hue: item.hue, seed: item.title.count)   // G62 living gradient
            if let art {
                AsyncImage(url: art) { ph in
                    if case .success(let i) = ph { i.resizable().aspectRatio(contentMode: .fill) } else { Color.clear }
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)   // scrim for the text
            }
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
        .onAppear { if item.query == nil, let a = soloArtist { AviArtistPhotos.shared.load(a) }; _ = tileArt.url(item.query) }
    }
}

// G72 (user 8:10, item 6): square thumbnail for the opening list panels - was a 3:4 rectangle ("ריבוע ולא מלבן").
// A single-artist item (station, "שירים לפי אמנים") shows the artist's photo; a mixed item shows the living gradient + title.
struct AviMiniTile: View {
    let item: AviShelfItem
    var size: CGFloat = 66
    @ObservedObject private var photos = AviArtistPhotos.shared
    private var soloArtist: String? { item.artists.count == 1 ? item.artists[0] : nil }
    var body: some View {
        ZStack {
            LinearGradient(colors: item.hue, startPoint: .topLeading, endPoint: .bottomTrailing)
            AviLivingBlobs(hue: item.hue, seed: item.title.count, scale: 0.4)
            if let a = soloArtist, photos.url(a) != nil {
                Cover(url: photos.url(a), size: size)   // square = this artist's photo
            } else {
                Text(item.title).font(.system(size: size * 0.18, weight: .bold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.6).padding(4)
            }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onAppear { if let a = soloArtist { AviArtistPhotos.shared.load(a) } }
    }
}

// G72 (user 8:10, item 4): no big square for stations - just a circle with the artist's photo (round = artist), name and "תחנת רדיו".
struct AviStationTile: View {
    let item: AviShelfItem
    @ObservedObject private var photos = AviArtistPhotos.shared
    var body: some View {
        VStack(spacing: 6) {
            Cover(url: item.artists.first.flatMap { photos.url($0) }, size: 130, round: true)
                .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 2))
            Text(item.title).font(.system(size: 14)).lineLimit(1).frame(width: 130)
            Text("תחנת רדיו").font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 130)
        }
        .onAppear { if let a = item.artists.first { AviArtistPhotos.shared.load(a) } }
    }
}

// Opens a collection as a list (mix/playlist). Station cards do NOT use this: they start playing at once.
// G84 (user 17:39, via main): every page a home card opens looks like the album page (AlbumView): a full-page
// tint, a centred square card, a white "הפעלה" capsule + glass shuffle, and numbered rows without thumbnails
// with "..." per row. The tint = the item's first hue at 55% over black (ESTIMATE - AlbumView averages the
// cover image; a computed item has no cover). No "+" button - a computed list cannot be starred.
struct AviItemListPage: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    let item: AviShelfItem
    @State private var tracks: [AviTrack] = []
    @State private var loaded = false
    private var tint: Color { item.hue.first ?? Color(red: 0.12, green: 0.14, blue: 0.2) }
    private var glass: Color { Color.white.opacity(0.22) }
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                AviScrollProbe()
                ZStack {
                    LinearGradient(colors: item.hue, startPoint: .topLeading, endPoint: .bottomTrailing)
                    AviLivingBlobs(hue: item.hue, seed: item.title.count)
                }
                .frame(width: 280, height: 280).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8).padding(.top, 8).padding(.bottom, 10)
                Text(item.title).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 24)
                if !item.artists.isEmpty {
                    Text(item.artists.prefix(6).joined(separator: ", ")).font(.system(size: 15)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center).padding(.horizontal, 24)
                }
                HStack(spacing: 14) {
                    Button { if let f = tracks.first { m.play(f, in: tracks) } } label: {
                        Label("הפעלה", systemImage: "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(tint)
                            .frame(maxWidth: .infinity).frame(height: 48).background(Capsule().fill(Color.white))
                    }.buttonStyle(.aviPress).disabled(tracks.isEmpty)
                    Button { if !tracks.isEmpty { let s = tracks.shuffled(); m.play(s[0], in: s) } } label: {
                        Image(systemName: "shuffle").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 48, height: 48).background(Circle().fill(glass))
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
                if !loaded { ProgressView().tint(.white).padding(.top, 20) }
                if loaded && tracks.isEmpty { Text("לא נמצאו שירים").foregroundStyle(.white.opacity(0.7)).padding(.top, 20) }
                ForEach(Array(tracks.enumerated()), id: \.element.id) { i, t in
                    VStack(spacing: 0) {
                        Rectangle().fill(Color.white.opacity(0.18)).frame(height: 0.5).padding(.leading, 16)
                        HStack(spacing: 10) {
                            HStack(spacing: 4) {   // Apple's "in library" dot, like AlbumView
                                Text("\(i + 1)").font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
                                Circle().fill(Color.white.opacity(m.isLiked(t) ? 0.75 : 0)).frame(width: 5, height: 5)
                            }.frame(width: 36)
                            Button { m.play(t, in: tracks) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title).font(.system(size: 17)).foregroundStyle(.white).fontWeight(m.current?.id == t.id ? .bold : .regular).lineLimit(1)
                                    if !t.artist.isEmpty { Text(t.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            AviSongMenu(t: t) { Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.8)).frame(width: 36, height: 36) }
                        }.padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }.aviFadeIn()
            }
            .padding(.bottom, 110)
        }
        .background(ZStack { Color.black; tint.opacity(0.55) }.ignoresSafeArea())
        .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .aviTracksScroll(chrome)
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
                    AviMiniTile(item: it).aviZoomSource(id: "mix-\(it.id)")   // G72: square thumbnail, not a rectangle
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
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76
    @State private var busy: String?
    private var top: [String] { freeze.artists(liked: m.lib.liked) }   // G48 weights, G76: frozen per slot (live until the first snapshot)
    private var mostPlayed: [AviTrack] {
        if !freeze.snap.mostPlayed.isEmpty { return freeze.snap.mostPlayed }   // G76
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
         AviShelfItem(title: "שירי אהבה", artists: ["עומר אדם", "עידן רייכל"], hue: aviRowPalette[9], query: "שירי אהבה ישראלים"),
         AviShelfItem(title: "שירי נוסטלגיה", artists: ["זוהר ארגוב", "חיים משה"], hue: aviRowPalette[0], query: "שירי נוסטלגיה ישראלים")]   // G72 item 2: 10-tile minimum (his 22:28 rule)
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
                            .background(ZStack {
                                LinearGradient(colors: Self.vibeColors[i % Self.vibeColors.count], startPoint: .topLeading, endPoint: .bottomTrailing)
                                AviLivingBlobs(hue: Self.vibeColors[i % Self.vibeColors.count], seed: i, scale: 0.55)   // G72 item 5 (user 8:10): subtle living background tinted per category - he asked for this row directly (supersedes G62's "static until he sends a video")
                            })
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }.buttonStyle(.aviPress)
                    }
                }.padding(.horizontal, 20)
            }
        }.aviFadeIn()
    }
    private static let vibeColors: [[Color]] = [[Color(hex: 0x1E9A9A), Color(hex: 0x46C28A)], [Color(hex: 0xE8602C), Color(hex: 0xF0476A)], [Color(hex: 0x2E7BD9), Color(hex: 0x6A2BFF)], [Color(hex: 0x7A3AD9), Color(hex: 0xC93A7A)], [Color(hex: 0x2EA86B), Color(hex: 0x1E9A9A)]]
}
