import SwiftUI

// G47: home data rows 3, 5, 8-16 + album-visit tracking + artist auto-star (spec 19:29-19:38, mock v6 approved 19:38).
// Uncompiled, nothing device-verified. EVERY row here is built from what the app has: this phone's listening stats/history,
// starred artists, and the catalogue calls already used elsewhere. Where Apple has editorial or server-side data (fans-also-like,
// trending, Replay), the row is an APPROXIMATION and the code comment says so. Rows rotate daily (seeded by the date).

enum AviDaily {
    static var day: Int { AviHomeSlot.ordinal }   // G76: seeded picks rotate at the 06/15/18 slots (Asia/Jerusalem), not daily
    /// Same order all day, different tomorrow. Seeded SplitMix64.
    static func shuffled<T>(_ a: [T], salt: Int = 0) -> [T] {
        var s = UInt64(truncatingIfNeeded: day &* 2654435761 &+ salt &* 40503)
        func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
        var r = a
        if r.count > 1 { for i in stride(from: r.count - 1, to: 0, by: -1) { r.swapAt(i, Int(next() % UInt64(i + 1))) } }
        return r
    }
}

// Albums he opened by choice (for the two "עוד כמו" rows). Recorded when an album page opens. Newest first, max 20.
@MainActor final class AviVisits: ObservableObject {
    static let shared = AviVisits()
    @Published private(set) var albums: [AviAlbumRef] = []
    private let key = "aviVisitedAlbums"
    private init() {
        if let d = UserDefaults.standard.data(forKey: key), let v = try? JSONDecoder().decode([AviStarAlbum].self, from: d) {
            albums = v.map { AviAlbumRef(id: $0.id, title: $0.title, thumb: $0.thumb.flatMap(URL.init(string:)), artistName: $0.artistName, year: $0.year, kind: $0.kind) }
        }
    }
    func record(_ a: AviAlbumRef) {
        guard !a.artistName.isEmpty else { return }
        albums.removeAll { $0.id == a.id }; albums.insert(a, at: 0); albums = Array(albums.prefix(20))
        let enc = albums.map { AviStarAlbum(id: $0.id, title: $0.title, thumb: $0.thumb?.absoluteString, artistName: $0.artistName, year: $0.year, kind: $0.kind) }
        if let d = try? JSONEncoder().encode(enc) { UserDefaults.standard.set(d, forKey: key) }
    }
}

// Artist with more than 1 hour of cumulative listening (all months in AviStats) is starred automatically, once.
// "Once" = remembered by name, so if he un-stars the artist it does not come back. Artist only; a song above 30 min is starred too (user 19:53, see checkSongs).
@MainActor final class AviAutoStar {
    static let shared = AviAutoStar()
    private let key = "aviAutoStarDone"
    private var busy = false
    weak var model: AviModel?                 // set by the home screen; songs are starred through it
    private let songKey = "aviAutoStarSongsDone"
    /// Song above 30 minutes of cumulative listening (all months) is starred once; un-starring sticks (user 19:53).
    private func checkSongs() {
        guard let model else { return }
        var secs: [String: Double] = [:]; var info: [String: AviStats.SongStat] = [:]
        for (_, months) in AviStats.shared.songs { for (id, st) in months { secs[id, default: 0] += st.seconds; info[id] = st } }
        var done = Set(UserDefaults.standard.stringArray(forKey: songKey) ?? [])
        var changed = false
        for (id, sec) in secs where sec >= 1800 && !done.contains(id) {
            guard let st = info[id] else { continue }
            let t = AviTrack(id: id, title: st.title, artist: st.artist)
            if !model.isLiked(t) { model.toggleLike(t) }
            done.insert(id); changed = true
        }
        if changed { UserDefaults.standard.set(Array(done), forKey: songKey) }
    }
    func check() {
        checkSongs()
        guard !busy else { return }
        var total: [String: Double] = [:]
        for (_, m) in AviStats.shared.artists { for (a, s) in m { total[a, default: 0] += s } }
        var done = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let due = total.filter { $0.value >= 3600 && !done.contains($0.key) }.map { $0.key }
        guard !due.isEmpty else { return }
        busy = true
        Task {
            for name in due {
                let want = AviAPI.norm(name)
                if let a = await AviAPI.searchArtists(name).prefix(5).first(where: { AviAPI.norm($0.name) == want }) {
                    if !AviStarStore.shared.isStarred(a) { AviStarStore.shared.toggle(a) }
                    done.insert(name)                      // only when an exact artist was found; otherwise retry later
                }
            }
            UserDefaults.standard.set(Array(done), forKey: key)
            busy = false
        }
    }
}

enum AviHomeSeeds {
    /// Artists by taste weight: listening seconds + starred artists + starred songs (AviTaste, G48).
    @MainActor static func topArtists(liked: [AviTrack] = []) -> [String] { AviHomeFreezeStore.shared.artists(liked: liked) }   // G76: frozen per slot
    static func artist(_ name: String) async -> AviArtist? {
        let want = AviAPI.norm(name)
        return await AviAPI.searchArtists(name).prefix(5).first { AviAPI.norm($0.name) == want }
    }
    /// APPROXIMATION of "fans of X also like": one album from each similar artist (catalogue "similar artists").
    static func albumsLike(_ name: String) async -> [AviAlbumRef] {
        guard let a = await artist(name) else { return [] }
        let sim = Array(await AviAPI.similarArtists(a.id).prefix(8))
        return await withTaskGroup(of: (Int, AviAlbumRef?).self) { g in
            for (i, s) in sim.enumerated() { g.addTask { (i, await AviAPI.releases(s.id).first { $0.kind.lowercased() == "album" }) } }
            var out: [(Int, AviAlbumRef)] = []
            for await (i, r) in g { if let r { out.append((i, r)) } }
            return out.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }
    /// Newest release (by year only; no day in the data) of each given artist.
    static func newest(_ names: [String]) async -> [AviAlbumRef] {
        await withTaskGroup(of: AviAlbumRef?.self) { g in
            for n in names { g.addTask { guard let a = await artist(n) else { return nil }; return await AviAPI.releases(a.id).first } }
            var out: [AviAlbumRef] = []
            for await r in g { if let r { out.append(r) } }
            return out.sorted { $0.year > $1.year }
        }
    }
    /// More albums from artists he listens to (the second-newest and older ones, so it differs from the "new" row).
    static func more(_ names: [String]) async -> [AviAlbumRef] {
        await withTaskGroup(of: [AviAlbumRef].self) { g in
            for n in names { g.addTask { guard let a = await artist(n) else { return [] }; return Array(await AviAPI.releases(a.id).filter { $0.kind.lowercased() == "album" }.dropFirst().prefix(2)) } }
            var out: [AviAlbumRef] = []
            for await r in g { out.append(contentsOf: r) }
            return out
        }
    }
}

// Square album shelf (square = album). Header arrow opens the shelf as a list.
struct AviAlbumShelf: View {
    let title: String
    let load: () async -> [AviAlbumRef]
    @State private var items: [AviAlbumRef] = []
    @State private var done = false
    var body: some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink { AviAlbumListPage(title: title, items: items) } label: {
                        HStack(spacing: 4) {
                            Text(title).font(.system(size: 22, weight: .bold))
                            Image(systemName: "chevron.forward").font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary)
                            Spacer()
                        }.padding(.horizontal, 20).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(items) { a in
                                NavigationLink(value: a) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Cover(url: a.thumb, size: 155, drift: true)
                                        Text(a.title).font(.system(size: 14)).lineLimit(1).frame(width: 155, alignment: .leading)
                                        Text(a.artistName).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).frame(width: 155, alignment: .leading)
                                    }.aviZoomSource(id: "album-\(a.id)")   // G61: card-to-page zoom (destination in aviDestinations)
                                }.buttonStyle(.aviPress)
                            }
                        }.padding(.horizontal, 20)
                    }
                }.aviFadeIn()
            }
        }
        .task { guard !done else { return }; done = true; items = await load() }
    }
}

struct AviAlbumListPage: View {
    let title: String; let items: [AviAlbumRef]
    var body: some View {
        List(items) { a in
            NavigationLink(value: a) {
                HStack(spacing: 12) {
                    Cover(url: a.thumb, size: 56).aviZoomSource(id: "album-\(a.id)")   // G61
                    VStack(alignment: .leading, spacing: 2) { Text(a.title).font(.system(size: 16, weight: .semibold)).lineLimit(1); Text(a.artistName).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }.listStyle(.plain).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

// Rows 3 and 5: "עוד כמו <album>" for an album he opened. Hidden until he has opened albums. slot 0 and 1 use different albums.
struct AviMoreLikeRow: View {
    let slot: Int
    @ObservedObject private var visits = AviVisits.shared
    var body: some View {
        let list = AviDaily.shuffled(visits.albums, salt: 3)
        if list.indices.contains(slot) {
            let a = list[slot]
            AviAlbumShelf(title: "עוד כמו \(a.title)") { await AviHomeSeeds.albumsLike(a.artistName) }.id(a.id)
        }
    }
}

// Rows 9 and 11: "מעריצי X אוהבים גם". X = one of his top artists, different for slot 0/1, rotating daily.
struct AviFansRow: View {
    @EnvironmentObject var m: AviModel
    let slot: Int
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76
    var body: some View {
        let names = Array(freeze.artists(liked: m.lib.liked).prefix(6))
        let rot = AviDaily.shuffled(names, salt: 5)
        if rot.indices.contains(slot) {
            AviAlbumShelf(title: "מעריצי \(rot[slot]) אוהבים גם") { await AviHomeSeeds.albumsLike(rot[slot]) }.id(rot[slot])
        }
    }
}

// Row 8: new items from his artists (newest by YEAR; the catalogue has no day).
struct AviNewItemsRow: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76
    var body: some View {
        let names = Array(AviDaily.shuffled(Array(freeze.artists(liked: m.lib.liked).prefix(12)), salt: 8).prefix(10))
        if !names.isEmpty { AviAlbumShelf(title: "חדש") { await AviHomeSeeds.newest(names) }.id(names.joined()) }
    }
}

// Row 13: more albums from his artists.
struct AviMoreFromRow: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76
    var body: some View {
        let names = Array(AviDaily.shuffled(Array(freeze.artists(liked: m.lib.liked).prefix(10)), salt: 13).prefix(5))
        if !names.isEmpty { AviAlbumShelf(title: "עוד מהאמנים שלך") { AviDaily.shuffled(await AviHomeSeeds.more(names), salt: 14) }.id(names.joined()) }
    }
}

// Row 10: favourite artists (starred, including auto-starred). Circle = artist. Tapping the photo plays a random mix of the artist at once.
struct AviFavArtistsRow: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var stars = AviStarStore.shared
    var body: some View {
        if !stars.artists.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text("אמנים מועדפים").font(.system(size: 22, weight: .bold)); Spacer() }.padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(stars.artistValues) { a in
                            // G79 (user 17:33, via main): the tap opens the artist page (it used to play a mix)
                            NavigationLink(value: a) {
                                VStack(spacing: 6) { Cover(url: a.avatar, size: 130, round: true); Text(a.name).font(.system(size: 14)).lineLimit(1).frame(width: 130) }
                            }.buttonStyle(.aviPress)
                        }
                    }.padding(.horizontal, 20)
                }
            }.aviFadeIn()
        }
    }
}

// Generic big-card row (same card as rows 1/4). Items rotate daily.
struct AviItemRow: View {
    let title: String; let items: [AviShelfItem]
    var keepOrder = false   // G72: "לפי מצב הרוח עכשיו" keeps its current-time tile first instead of the daily shuffle
    var body: some View {
        let list = keepOrder ? items : AviDaily.shuffled(items, salt: title.count)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AviLinkHeader(title: title, items: list)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 13) { ForEach(aviRecolor(list)) { it in NavigationLink { AviItemListPage(item: it).aviZoomDestination(id: "mix-\(it.id)") } label: { AviBigCard(item: it).aviZoomSource(id: "mix-\(it.id)") }.buttonStyle(.aviPress) } }   // G61: card-to-page zoom
                        .padding(.horizontal, 20)
                }
            }.aviFadeIn()
        }
    }
}

// Row 12: Replay. APPROXIMATION: his most-played songs on THIS phone since the app started counting (all months), not Apple's yearly Replay.
// G72 (user 8:10, item 3): a second square with a listening summary (his earlier explanation), living gradient under his G62 conditions.
struct AviReplayRow: View {
    @ObservedObject private var stats = AviStats.shared
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76: frozen per slot; live stats are the fallback before the first snapshot
    private var tracks: [AviTrack] {
        if !freeze.frozenSongs.isEmpty { return freeze.frozenSongs.prefix(30).map { AviTrack(id: $0.id, title: $0.title, artist: $0.artist) } }
        var agg: [String: AviStats.SongStat] = [:]
        for months in stats.songs.values { for (id, s) in months {
            var x = agg[id] ?? AviStats.SongStat(title: s.title, artist: s.artist, seconds: 0, plays: 0); x.seconds += s.seconds; x.plays += s.plays; agg[id] = x } }
        let top = agg.sorted { $0.value.plays != $1.value.plays ? $0.value.plays > $1.value.plays : $0.value.seconds > $1.value.seconds }.prefix(30)
        return top.map { AviTrack(id: $0.key, title: $0.value.title, artist: $0.value.artist) }
    }
    private var replayItem: AviShelfItem {
        AviShelfItem(title: "Replay", artists: Array(Set(tracks.map { $0.artist })).prefix(8).map { $0 }, hue: [Color(hex: 0xF28C28), Color(hex: 0x7A3AD9)], tracks: tracks)
    }
    var body: some View {
        if tracks.count >= 5 {
            VStack(alignment: .leading, spacing: 12) {
                AviLinkHeader(title: "Replay", items: [replayItem])   // G82 (user 17:36): English, like Apple. The summary square waits for his design - do not touch it.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 13) {
                        NavigationLink { AviItemListPage(item: replayItem).aviZoomDestination(id: "mix-\(replayItem.id)") } label: { AviBigCard(item: replayItem).aviZoomSource(id: "mix-\(replayItem.id)") }.buttonStyle(.aviPress)   // G61 zoom
                        AviListenSummaryCard()
                    }.padding(.horizontal, 20)
                }
            }.aviFadeIn()
        }
    }
}

// G72 item 3: listening-summary square - total listening time, top artist and top song from THIS phone's stats (all months).
// Information card (no tap action); living gradient per his G62 conditions, static under Reduce Motion.
struct AviListenSummaryCard: View {
    @ObservedObject private var stats = AviStats.shared
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76: frozen per slot; live stats are the fallback before the first snapshot
    private var totalSeconds: Double {
        if !freeze.snap.slot.isEmpty { return freeze.snap.songs.reduce(0) { $0 + $1.seconds } }
        return stats.songs.values.reduce(0) { a, m in a + m.values.reduce(0) { $0 + $1.seconds } }
    }
    private var topArtist: String? {
        if !freeze.snap.slot.isEmpty { return freeze.snap.artistTotals.max { $0.value < $1.value }?.key }
        var t: [String: Double] = [:]
        for (_, m) in stats.artists { for (a, s) in m { t[a, default: 0] += s } }
        return t.max { $0.value < $1.value }?.key
    }
    private var topSong: (String, Int)? {
        if !freeze.snap.slot.isEmpty { return freeze.snap.songs.max { $0.plays < $1.plays }.map { ($0.title, $0.plays) } }
        var agg: [String: (String, Int)] = [:]
        for (_, m) in stats.songs { for (id, s) in m { let x = agg[id] ?? (s.title, 0); agg[id] = (x.0, x.1 + s.plays) } }
        return agg.max { $0.value.1 < $1.value.1 }.map { ($0.value.0, $0.value.1) }
    }
    private var timeText: String {
        let h = totalSeconds / 3600
        return h >= 1 ? String(format: "%.0f", h) + " שעות" : "\(Int(totalSeconds / 60)) דקות"
    }
    var body: some View {
        let hue = [Color(hex: 0x1E9A9A), Color(hex: 0x2E7BD9)]
        ZStack {
            LinearGradient(colors: hue, startPoint: .topLeading, endPoint: .bottomTrailing)
            AviLivingBlobs(hue: hue, seed: 5)
            VStack(alignment: .leading, spacing: 6) {
                Text("סיכום האזנה").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text(timeText).font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                if let a = topArtist { Text("אמן מוביל: \(a)").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.92)).lineLimit(1) }
                if let s = topSong { Text("שיר מוביל: \(s.0) · \(s.1) השמעות").font(.system(size: 14)).foregroundStyle(.white.opacity(0.85)).lineLimit(2) }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 238, height: 318).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

// G80 (user 17:34, via main): rows of recommended SONGS in the style of what he hears - the seeds vary per slot
// (not a fixed artist), and the lists refresh only at the G76 slot points (they live in the frozen snapshot).
// G81 (user 17:35, via main): the title is "מעריצי <אמן> אוהבים" with the artist's round photo at its end;
// tapping the title or the photo opens the artist page (resolved async - the row stores only the name).
struct AviRecommendedRow: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var freeze = AviHomeFreezeStore.shared
    @ObservedObject private var photos = AviArtistPhotos.shared
    let index: Int
    @State private var artist: AviArtist?
    private var row: AviRecRow? { freeze.snap.recRows.indices.contains(index) ? freeze.snap.recRows[index] : nil }
    var body: some View {
        if let row, row.tracks.count >= 6 {
            VStack(alignment: .leading, spacing: 12) {
                header(row.artist)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(row.tracks) { t in
                            Button { m.play(t, in: row.tracks) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Art(t: t, size: 140, drift: true).frame(width: 140, height: 140).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    Text(t.title).font(.system(size: 14)).lineLimit(1).frame(width: 140, alignment: .leading)
                                    Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).frame(width: 140, alignment: .leading)
                                }
                            }.buttonStyle(.aviPress)
                        }
                    }.padding(.horizontal, 20).scrollTargetLayout()
                }.scrollTargetBehavior(.viewAligned)
            }.aviFadeIn()
            .onAppear { AviArtistPhotos.shared.load(row.artist) }
            .task { if artist == nil { artist = await AviHomeSeeds.artist(row.artist) } }
        }
    }
    @ViewBuilder private func header(_ name: String) -> some View {
        let label = HStack(spacing: 10) {
            Text("מעריצי \(name) אוהבים").font(.system(size: 22, weight: .bold))
            Spacer()
            Cover(url: photos.url(name), size: 30, round: true)   // circle = artist
        }.padding(.horizontal, 20).contentShape(Rectangle())
        if let artist {
            NavigationLink(value: artist) { label }.buttonStyle(.plain)   // title AND photo open the artist page (G81)
        } else {
            label   // not resolved yet - shows but does not navigate
        }
    }
}

// Rows 14-16: query-based cards. 14 trending in Israel and 15 per-genre playlists are APPROXIMATIONS (piped search, no chart source);
// 16 picks a mood by time of day (there is no "last hour" mood data).
enum AviQueryRows {
    // G72 (user 8:10, item 2): filled to the 10-tile minimum (his 22:28 rule: every home row shows at least 10 squares).
    static var trending: [AviShelfItem] {
        [("להיטים חדשים", "להיטים חדשים ישראל 2026"),
         ("השבוע בישראל", "שירים חדשים השבוע ישראל"),
         ("חדש במזרחית", "שירים מזרחיים חדשים 2026"),
         ("חדש בפופ", "פופ ישראלי חדש 2026"),
         ("קליפים חדשים", "קליפים חדשים ישראל"),
         ("שירי חתונה חדשים", "שירי חתונה חדשים 2026"),
         ("טרנדים ברשת", "שירים ויראליים ישראל טיקטוק"),
         ("אלבומים חדשים", "אלבומים חדשים ישראל 2026"),
         ("עולים במהירות", "שירים עולים ישראל"),
         ("גלגלצ ורדיו", "גלגלצ פלייליסט להיטים")].map { AviShelfItem(title: $0.0, artists: ["ישראל"], hue: [Color(hex: 0xE8602C), Color(hex: 0xF0476A)], query: $0.1) }
    }
    static var genres: [AviShelfItem] {
        [AviShelfItem(title: "ים תיכוני", artists: ["אייל גולן", "משה פרץ"], hue: [Color(hex: 0xC9892E), Color(hex: 0xD9482E)], query: "פופ ים תיכוני להיטים"),
         AviShelfItem(title: "מזרחית", artists: ["עומר אדם", "זהבה בן"], hue: [Color(hex: 0xE8602C), Color(hex: 0xC93A7A)], query: "מוזיקה מזרחית להיטים"),
         AviShelfItem(title: "פופ ישראלי", artists: ["נועה קירל", "סטטיק ובן אל"], hue: [Color(hex: 0xF0476A), Color(hex: 0xFF9AA8)], query: "פופ ישראלי להיטים"),
         AviShelfItem(title: "רוק ישראלי", artists: ["שלמה ארצי", "אריק איינשטיין"], hue: [Color(hex: 0x1E9A9A), Color(hex: 0x2E7BD9)], query: "רוק ישראלי קלאסי"),
         AviShelfItem(title: "חסידי", artists: ["מרדכי בן דוד"], hue: [Color(hex: 0x6A2BFF), Color(hex: 0x2E7BD9)], query: "שירים חסידיים"),
         AviShelfItem(title: "להיטי עבר", artists: ["זהבה בן", "עופר לוי"], hue: aviRowPalette[1], query: "להיטי עבר ישראליים"),
         AviShelfItem(title: "ארץ ישראלי", artists: ["אריק איינשטיין", "שלמה ארצי"], hue: aviRowPalette[2], query: "זמר עברי קלאסי ארץ ישראל"),
         AviShelfItem(title: "ערבית", artists: ["אום כלתום"], hue: aviRowPalette[3], query: "מוזיקה ערבית אמיתית"),
         AviShelfItem(title: "שירי שבת", artists: ["ישי ריבו"], hue: aviRowPalette[4], query: "שירי שבת נשמה"),
         AviShelfItem(title: "נוסטלגיה", artists: ["זוהר ארגוב", "חיים משה"], hue: aviRowPalette[5], query: "שירי נוסטלגיה ישראלים")]
    }
    static var byHour: [AviShelfItem] {
        // G72 item 2: 10 tiles; the one matching the current hour leads (AviItemRow keepOrder keeps it there).
        let base: [(String, String, String)] = [
            ("בוקר טוב", "שירים שמחים", "שירים שמחים לבוקר"),
            ("קפה של בוקר", "שירים רגועים", "שירים רגועים לבוקר קפה"),
            ("לדרך", "שירים לנסיעה", "שירים לנסיעה"),
            ("אחר צהריים קליל", "שירים קלילים", "שירים קלילים אחר הצהריים"),
            ("ערב רגוע", "שירים רגועים", "שירי ערב רגועים"),
            ("מסיבת ערב", "שירי מסיבה", "שירי מסיבה ישראלים"),
            ("לילה", "שירי לילה", "שירי לילה רגועים"),
            ("לפני השינה", "שירים שקטים", "שירים רגועים לפני השינה"),
            ("ריכוז ועבודה", "מוזיקה שקטה", "מוזיקה שקטה לריכוז עבודה"),
            ("שבת ונשמה", "שירי שבת", "שירי שבת נשמה")]
        let h = Calendar.current.component(.hour, from: Date())
        let lead = h >= 5 && h < 11 ? 0 : h >= 11 && h < 17 ? 2 : h >= 17 && h < 22 ? 4 : 6
        return (Array(base[lead...]) + Array(base[..<lead])).map { AviShelfItem(title: $0.0, artists: [$0.1], hue: aviRowPalette[0], query: $0.2) }
    }
}

// P3: "שירים לפי אמנים": one tile per top artist. G72 (user 8:10, item 7): SQUARE artist photo, not a rectangle.
// Tap opens the artist's songs in the album-style page (his 22:28 rule). Photos load once and cache (AviArtistPhotos).
struct AviByArtistRow: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var photos = AviArtistPhotos.shared
    @ObservedObject private var freeze = AviHomeFreezeStore.shared   // G76
    var body: some View {
        let names = Array(freeze.artists(liked: m.lib.liked).prefix(10))
        if names.count >= 3 {
            VStack(alignment: .leading, spacing: 12) {
                AviLinkHeader(title: "שירים לפי אמנים", items: names.map { AviShelfItem(title: $0, artists: [$0], hue: aviRowPalette[0], query: $0) })
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(names, id: \.self) { n in
                            let it = AviShelfItem(title: n, artists: [n], hue: aviRowPalette[0], query: n)
                            NavigationLink { AviItemListPage(item: it).aviZoomDestination(id: "mix-\(it.id)") } label: {
                                VStack(spacing: 6) {
                                    Cover(url: photos.url(n), size: 155)   // square = the artist's photo
                                    Text(n).font(.system(size: 14)).lineLimit(1).frame(width: 155)
                                }.aviZoomSource(id: "mix-\(it.id)")
                            }.buttonStyle(.aviPress)
                            .onAppear { AviArtistPhotos.shared.load(n) }
                        }
                    }.padding(.horizontal, 20)
                }
            }.aviFadeIn()
        }
    }
}

// P3: "שירים לפי אלבומים": albums he opened (AviVisits), up to 10.
struct AviByAlbumRow: View {
    @ObservedObject private var visits = AviVisits.shared
    var body: some View {
        let list = Array(visits.albums.prefix(10))
        if list.count >= 2 { AviAlbumShelf(title: "שירים לפי אלבומים") { list }.id(list.map { $0.id }.joined()) }
    }
}
