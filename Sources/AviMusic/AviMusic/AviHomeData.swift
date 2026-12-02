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
                AviLinkHeader(title: "Replay", items: [replayItem])   // G82 (user 17:36): English, like Apple
                // G83 (user 17:38, via main, spec video): two orange Replay cards - the year card (minutes +
                // top artists) and the current-month card - each opening AviReplayPage at its period.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 13) {
                        NavigationLink { AviReplayPage(year: AviReplayData.thisYear, month: nil) } label: { AviReplayHomeCard(month: nil) }.buttonStyle(.aviPress)
                        NavigationLink { AviReplayPage(year: AviReplayData.thisYear, month: AviReplayData.thisMonth) } label: { AviReplayHomeCard(month: AviReplayData.thisMonth) }.buttonStyle(.aviPress)
                    }.padding(.horizontal, 20)
                }
            }.aviFadeIn()
        }
    }
}

// G83: Replay period math over this phone's own stats (AviStats per-month buckets, a song counts after 30 s).
@MainActor enum AviReplayData {
    static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!; return c }
    static var thisYear: Int { cal.component(.year, from: Date()) }
    static var thisMonth: Int { cal.component(.month, from: Date()) }
    static let monthNames = ["ינואר", "פברואר", "מרץ", "אפריל", "מאי", "יוני", "יולי", "אוגוסט", "ספטמבר", "אוקטובר", "נובמבר", "דצמבר"]
    static let monthShort = ["ינו׳", "פבר׳", "מרץ", "אפר׳", "מאי", "יוני", "יולי", "אוג׳", "ספט׳", "אוק׳", "נוב׳", "דצמ׳"]

    static func keys(year: Int, month: Int?) -> [String] {
        if let month { return [String(format: "%04d-%02d", year, month)] }
        return (1...12).map { String(format: "%04d-%02d", year, $0) }
    }
    static func seconds(year: Int, month: Int?) -> Double {
        keys(year: year, month: month).reduce(0) { $0 + (AviStats.shared.songs[$1]?.values.reduce(0) { $0 + $1.seconds } ?? 0) }
    }
    static func minutes(year: Int, month: Int?) -> Int { Int(seconds(year: year, month: month) / 60) }
    static func topArtists(year: Int, month: Int?, limit: Int = 10) -> [(String, Double)] {
        var t: [String: Double] = [:]
        for k in keys(year: year, month: month) { for (a, s) in AviStats.shared.artists[k] ?? [:] { t[a, default: 0] += s } }
        return t.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) }
    }
    static func topSongs(year: Int, month: Int?, limit: Int = 10) -> [(String, AviStats.SongStat)] {
        var agg: [String: AviStats.SongStat] = [:]
        for k in keys(year: year, month: month) { for (id, s) in AviStats.shared.songs[k] ?? [:] {
            var x = agg[id] ?? AviStats.SongStat(title: s.title, artist: s.artist, seconds: 0, plays: 0); x.seconds += s.seconds; x.plays += s.plays; agg[id] = x } }
        return agg.sorted { $0.value.plays != $1.value.plays ? $0.value.plays > $1.value.plays : $0.value.seconds > $1.value.seconds }.prefix(limit).map { ($0.key, $0.value) }
    }
    static var years: [Int] {
        var s = Set([thisYear])
        for k in AviStats.shared.songs.keys { if let y = Int(k.prefix(4)) { s.insert(y) } }
        for k in AviStats.shared.days.keys { if let y = Int(k.prefix(4)) { s.insert(y) } }
        return s.sorted(by: >)
    }
    static func periodName(year: Int, month: Int?) -> String { month.map { "\(monthNames[$0 - 1]) \(year)" } ?? "שנת \(year)" }
}

// G83 (spec video): one orange Replay card on home. Year card: "Replay" label, huge minutes with ׳, the
// period's top artists at the bottom. Month card: "ה-Replay שלך ל<חודש> כבר כאן" + a status line.
struct AviReplayHomeCard: View {
    let month: Int?        // nil = the whole year
    @ObservedObject private var stats = AviStats.shared
    private var year: Int { AviReplayData.thisYear }
    var body: some View {
        let minutes = AviReplayData.minutes(year: year, month: month)
        let artists = AviReplayData.topArtists(year: year, month: month, limit: 6).map { $0.0 }
        ZStack {
            LinearGradient(colors: [Color(hex: 0xF2561D), Color(hex: 0xFAA63A)], startPoint: .top, endPoint: .bottom)   // ESTIMATE of the video's orange gradient
            VStack(alignment: .leading, spacing: 0) {
                Text("Replay").font(.system(size: 15, weight: .bold)).foregroundStyle(.white.opacity(0.95))
                Spacer()
                if let month {
                    Text("ה-Replay שלך ל\(AviReplayData.monthNames[month - 1]) כבר כאן")
                        .font(.system(size: 24, weight: .bold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Spacer().frame(height: 8)
                    Text(minutes > 0 ? "\(minutes.formatted()) דקות עד כה" : "עוד אין האזנה בתקופה הזו")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("\(minutes.formatted())'").font(.system(size: 64, weight: .bold)).foregroundStyle(.white)
                    Spacer().frame(height: 6)
                    Text(artists.joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.9)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 165, height: 250).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))   // ESTIMATE size read from the video
    }
}

// G83 (spec video): the Replay page. Year pill + month chips over this phone's stats; an empty period shows
// the video's empty state; otherwise a minutes headline, numbered top-artist photo cards and top-song rows,
// milestone rings, and a listen-again banner. Share = a text summary (the video's toolbar share icon).
// NOT in the video's data we can build: top ALBUMS (no album listening stats exist) - omitted, reported.
struct AviReplayPage: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    @ObservedObject private var stats = AviStats.shared
    @State var year: Int
    @State var month: Int?
    init(year: Int, month: Int?) { _year = State(initialValue: year); _month = State(initialValue: month) }

    private var minutes: Int { AviReplayData.minutes(year: year, month: month) }
    private var artists: [(String, Double)] { AviReplayData.topArtists(year: year, month: month) }
    private var songs: [(String, AviStats.SongStat)] { AviReplayData.topSongs(year: year, month: month) }
    private var tracks: [AviTrack] { songs.map { AviTrack(id: $0.0, title: $0.1.title, artist: $0.1.artist) } }
    private var shareText: String {
        "ה-Replay שלי בחיים שלי: \(minutes.formatted()) דקות ב\(AviReplayData.periodName(year: year, month: month))" + (artists.first.map { " · האמן המוביל: \($0.0)" } ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                AviScrollProbe()
                controls
                if minutes <= 0 && songs.isEmpty { emptyState } else {
                    headline
                    artistSection
                    songSection
                    milestones
                    listenAgain
                }
            }.padding(.bottom, 110)
        }
        .background(ZStack { Color.black; RadialGradient(colors: [Color(hex: 0xF2561D).opacity(0.4), .clear], center: .topLeading, startRadius: 10, endRadius: 360) }.ignoresSafeArea())   // the video's orange glow
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up") } } }
        .aviTracksScroll(chrome)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Replay").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
            Menu {
                ForEach(AviReplayData.years, id: \.self) { y in Button("\(y)") { year = y } }
            } label: {
                HStack(spacing: 4) {
                    Text("\(year)").font(.system(size: 15, weight: .bold))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
                }.foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 7).background(aviRed, in: Capsule())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(title: "\(year)", selected: month == nil) { month = nil }
                    ForEach(1...12, id: \.self) { mo in chip(title: AviReplayData.monthShort[mo - 1], selected: month == mo) { month = mo } }
                }.padding(.horizontal, 20)
            }.padding(.horizontal, -20)
        }.padding(.horizontal, 20).padding(.top, 4)
    }
    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? .white : .white.opacity(0.75))
                .padding(.horizontal, 13).padding(.vertical, 7)
                .background(selected ? aviRed : Color.white.opacity(0.14), in: Capsule())
        }.buttonStyle(.plain)
    }

    private var emptyState: some View {   // the video's empty state, verbatim text
        VStack(spacing: 14) {
            Spacer(minLength: 40)
            Image(systemName: "chart.bar.fill").font(.system(size: 44)).foregroundStyle(aviRed)
            Text("אין האזנה בתקופה הזו").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
            Text("שיר נספר אחרי 30 שניות האזנה. ככל שתשמע, כאן יופיעו הדקות, האומנים והשירים המובילים שלך.")
                .font(.system(size: 15)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).padding(.horizontal, 40)
            Spacer(minLength: 40)
        }.frame(maxWidth: .infinity)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(minutes.formatted()) דקות").font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
            Text(AviReplayData.periodName(year: year, month: month)).font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
        }.padding(.horizontal, 20)
    }

    private var artistSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("האומנים המובילים שלך").font(.system(size: 20, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(artists.enumerated()), id: \.offset) { i, a in
                        AviReplayArtistCard(rank: i + 1, name: a.0, minutes: Int(a.1 / 60))
                    }
                }.padding(.horizontal, 20)
            }
        }
    }

    private var songSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("השירים המובילים שלך").font(.system(size: 20, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 20).padding(.bottom, 10)
            ForEach(Array(songs.enumerated()), id: \.element.0) { i, s in
                let t = AviTrack(id: s.0, title: s.1.title, artist: s.1.artist)
                VStack(spacing: 0) {
                    Button { m.play(t, in: tracks) } label: {
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.system(size: 16)).foregroundStyle(.white.opacity(0.6)).frame(width: 24)
                            Art(t: t, size: 48).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.1.title).font(.system(size: 16)).foregroundStyle(.white).lineLimit(1)
                                Text("\(s.1.artist) · \(s.1.plays) השמעות").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if i < songs.count - 1 { Rectangle().fill(Color.white.opacity(0.15)).frame(height: 0.5).padding(.leading, 16).padding(.vertical, 6) }
                }.padding(.horizontal, 20)
            }
        }
    }

    // "אבני הדרך שלך" (the video's gradient rings). Minutes milestones get an exact date from the daily buckets
    // (AviStats.days); the artist milestone's date is the 1st of the crossing month (ESTIMATE - artists are
    // stored per month, not per day). Shown: the highest crossed milestone of each kind, like the video.
    struct MilestoneRing { let number: String; let label: String; let date: Date? }   // internal: AviMilestoneRing (file scope) takes one
    private func milestoneRings() -> [MilestoneRing] {
        var out: [MilestoneRing] = []
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.locale = Locale(identifier: "en_US_POSIX")
        let days = stats.days.compactMap { k, v -> (Date, Double)? in df.date(from: k).map { ($0, v) } }.sorted { $0.0 < $1.0 }
        var cum = 0.0; var ti = 0; var crossed: (Int, Date)?
        let thresholds = [100, 250, 500, 1000, 2500, 5000, 10000, 25000]
        for (d, s) in days {
            cum += s
            while ti < thresholds.count && cum >= Double(thresholds[ti]) * 60 { crossed = (thresholds[ti], d); ti += 1 }
        }
        if let c = crossed { out.append(MilestoneRing(number: c.0.formatted(), label: "דקות האזנה", date: c.1)) }
        var firstSeen: [String: String] = [:]   // artist -> first yyyy-MM it appears in
        for (k, months) in stats.artists { for a in months.keys { firstSeen[a] = min(firstSeen[a] ?? k, k) } }
        let aThresholds = [10, 25, 50, 100, 250, 500]
        if let t = aThresholds.last(where: { firstSeen.count >= $0 }) {
            let firsts = firstSeen.values.sorted()
            out.append(MilestoneRing(number: t.formatted(), label: "אומנים שונים", date: df.date(from: firsts[t - 1] + "-01")))
        }
        return out
    }
    private var milestones: some View {
        let rings = milestoneRings()
        return Group {
            if !rings.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("אבני הדרך שלך").font(.system(size: 20, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 20)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) { ForEach(rings, id: \.label) { r in AviMilestoneRing(ring: r) } }.padding(.horizontal, 20)
                    }
                }
            }
        }
    }

    private var listenAgain: some View {
        Button { if let f = tracks.first { m.play(f, in: tracks) } } label: {
            ZStack {
                LinearGradient(colors: [Color(hex: 0xF2561D), Color(hex: 0xFAA63A)], startPoint: .leading, endPoint: .trailing)
                HStack {
                    Text("להאזין שוב לשירים המובילים של \(AviReplayData.periodName(year: year, month: month))").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                    Spacer()
                    Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white)
                }.padding(16)
            }.frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.aviPress).padding(.horizontal, 20)
    }
}

// The video's milestone ring: rainbow angular-gradient stroke, number inside, label + date below.
private struct AviMilestoneRing: View {
    let ring: AviReplayPage.MilestoneRing
    private static let df: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "he_IL"); f.dateFormat = "d 'ב'MMMM yyyy"; return f }()
    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(AngularGradient(colors: [Color(hex: 0xFA2D48), .orange, .yellow, .green, .blue, .purple, Color(hex: 0xFA2D48)], center: .center), lineWidth: 10)
                Text(ring.number).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
            }.frame(width: 110, height: 110)
            Text(ring.label).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            if let d = ring.date { Text("הושמע בתאריך \(Self.df.string(from: d))").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)) }
        }
    }
}

// A numbered top-artist card (the video's האומנים המובילים): photo, big rank + name on top, minutes at the
// bottom; taps open the artist page (resolved async - same path as the G81 recommendation rows).
private struct AviReplayArtistCard: View {
    let rank: Int
    let name: String
    let minutes: Int
    @ObservedObject private var photos = AviArtistPhotos.shared
    @State private var artist: AviArtist?
    var body: some View {
        let card = ZStack(alignment: .topLeading) {
            Cover(url: photos.url(name), size: 190).frame(width: 150, height: 190).clipped()
            LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(rank)").font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
                    Text(name).font(.system(size: 15, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                }.padding(10)
                Spacer()
                Text("\(minutes.formatted()) דקות").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.95)).padding(10)
            }
        }
        .frame(width: 150, height: 190).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onAppear { AviArtistPhotos.shared.load(name) }
        .task { if artist == nil { artist = await AviHomeSeeds.artist(name) } }
        return Group {
            if let artist { NavigationLink(value: artist) { card }.buttonStyle(.aviPress) } else { card }
        }
    }
}

// G86 (user 17:40, via main): "פופולרי" - the 10 most popular songs now. Source: YouTube trends in Israel via
// the free Piped /trending endpoint (the same hosts as search; no account). Honesty: trending is a rolling
// "these days" window, not a precise calendar month. Frozen per G76 slot with the rest of the home.
struct AviPopularRow: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var freeze = AviHomeFreezeStore.shared
    var body: some View {
        let tracks = Array(freeze.snap.popular.prefix(10))
        if tracks.count >= 6 {
            VStack(alignment: .leading, spacing: 12) {
                Text("פופולרי").font(.system(size: 22, weight: .bold)).padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(tracks) { t in
                            Button { m.play(t, in: tracks) } label: {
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
        }
    }
}

// G72 item 3's listening-summary square was REPLACED by the G83 Replay cards + page (his spec video, 17:38).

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
        // G76 q2 (user "מאשר" 17:48, via main): the mood row freezes per slot like every home row - the
        // leading tile follows the slot anchor hour (06/15/18), not the live clock.
        let h = AviHomeSlot.anchorHour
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
