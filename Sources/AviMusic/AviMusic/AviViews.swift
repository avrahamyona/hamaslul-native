import SwiftUI

let aviRed = Color(hex: 0xFA2D48)

struct AviRoot: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    @State private var tab = UserDefaults.standard.integer(forKey: "aviTab") // aviTab key exists only in CI screenshot runs
    @State private var showFull = false

    var body: some View {
        TabView(selection: $tab) {
            AviHome(onExit: onExit).tabItem { Label("בית", systemImage: "house.fill") }.tag(0)
            AviBrowse().tabItem { Label("חדש", systemImage: "square.grid.2x2.fill") }.tag(1)
            PodcastsTab().tabItem { Label("פודקאסטים", systemImage: "mic.fill") }.tag(2)
            AviLibraryView().tabItem { Label("ספריה", systemImage: "music.note.list") }.tag(3)
            AviSearchB().tabItem { Label("חיפוש", systemImage: "magnifyingglass") }.tag(4)
        }
        .tint(aviRed)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if m.current != nil { MiniPlayer { showFull = true }.padding(.bottom, 49) }
        }
        .sheet(isPresented: $showFull) { FullPlayer() }
        .overlay(alignment: .bottom) { AviToast().padding(.bottom, 130).allowsHitTesting(false) }
        .animation(.easeInOut(duration: 0.2), value: m.toast)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.light)
    }
}

struct Art: View {
    let t: AviTrack
    var size: CGFloat
    var body: some View {
        AsyncImage(url: t.thumb) { ph in
            switch ph {
            case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
            default: Color(white: 0.92).overlay(Image(systemName: "music.note").foregroundStyle(.gray))
            }
        }
        .frame(width: size, height: size).clipped()
        .clipShape(RoundedRectangle(cornerRadius: size > 100 ? 14 : 6, style: .continuous))
    }
}

struct TrackRow: View {
    @EnvironmentObject var m: AviModel
    let t: AviTrack
    let list: [AviTrack]
    @State private var dragX: CGFloat = 0
    @State private var reveal: QueuePlacement? = nil
    @State private var newPL = false
    @State private var plName = ""
    @State private var dest: AviDest?
    var body: some View {
        let placement: QueuePlacement? = reveal ?? (dragX < -14 ? .next : dragX > 14 ? .end : nil)
        ZStack(alignment: .trailing) {
            if let p = placement {
                HStack {
                    if p == .end { queueBadge(p); Spacer() } else { Spacer(); queueBadge(p) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(aviRed.opacity(min(1, abs(dragX) / 54 + (reveal != nil ? 1 : 0))))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            Button { m.play(t, in: list.count > 1 ? list : nil) } label: {
                HStack(spacing: 12) {
                    Art(t: t, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.system(size: 16)).foregroundStyle(m.current?.id == t.id ? aviRed : .primary).lineLimit(1)
                    Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Menu {
                    Button { m.toggleLike(t) } label: { Label(m.isLiked(t) ? "הסר מהאהובים" : "אהבתי", systemImage: m.isLiked(t) ? "heart.slash" : "heart") }
                    Button { m.playNext(t) } label: { Label("נגן הבא", systemImage: "text.insert") }
                    Button { m.station(from: t); m.flash("מתחילה תחנה מהשיר") } label: { Label("יצירת תחנה", systemImage: "dot.radiowaves.left.and.right") }
                    Button { Task { if let a = await AviNav.artist(for: t) { dest = .artist(a) } else { m.flash("לא נמצא אומן מדויק") } } } label: { Label("מעבר לאומן", systemImage: "music.mic") }
                    Button { Task { if let a = await AviNav.album(for: t) { dest = .album(a) } else { m.flash("לא נמצא אלבום מדויק לשיר") } } } label: { Label("מעבר לאלבום", systemImage: "square.stack") }
                    Button { m.addToEnd(t) } label: { Label("הוסף לסוף התור", systemImage: "text.badge.plus") }
                    ShareLink(item: URL(string: "https://music.youtube.com/watch?v=\(t.id)")!, subject: Text(t.title), message: Text("\(t.title) · \(t.artist)")) { Label("שתף", systemImage: "square.and.arrow.up") }
                    Menu {
                        ForEach(m.lib.playlists) { p in
                            Button(p.name) { m.add(t, toPlaylist: p.id) }
                        }
                        Button { newPL = true } label: { Label("פלייליסט חדש", systemImage: "plus") }
                    } label: { Label("הוסף לפלייליסט", systemImage: "music.note.list") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 32, height: 32) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
            .background(Color(.systemBackground))
            .offset(x: dragX)
            .highPriorityGesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { v in
                        guard abs(v.translation.width) > abs(v.translation.height) * 1.3 else { return }
                        dragX = max(-112, min(112, v.translation.width))
                    }
                    .onEnded { v in
                        let dx = v.translation.width
                        let p: QueuePlacement = dx < 0 ? .next : .end
                        if abs(dx) >= 100 {
                            if m.queue.isEmpty { m.flash("התחל לנגן שיר לפני הוספה לתור") }
                            else if p == .next { m.playNext(t) } else { m.addToEnd(t) }
                        } else if abs(dx) >= 40 {
                            reveal = p
                            Task { try? await Task.sleep(nanoseconds: 1_800_000_000); reveal = nil }
                        }
                        withAnimation(.easeOut(duration: 0.18)) { dragX = 0 }
                    }
            )
        }
        .sheet(item: $dest) { AviDestSheet(d: $0) }
        .alert("פלייליסט חדש", isPresented: $newPL) {
            TextField("שם", text: $plName)
            Button("צור והוסף") {
                let n = plName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { m.add(t, toPlaylist: m.createPlaylist(n)) }
                plName = ""
            }
            Button("ביטול", role: .cancel) { plName = "" }
        }
    }

    private func queueBadge(_ p: QueuePlacement) -> some View {
        VStack(spacing: 4) {
            Image(systemName: p == .next ? "text.insert" : "text.badge.plus")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            Text(p == .next ? "הבא בתור" : "בסוף התור").font(.caption2).foregroundStyle(.white)
        }.frame(width: 72)
    }
}

private enum QueuePlacement { case next, end }

struct AviHome: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    private let moods: [(String, String)] = [
        ("מוזיקה ים תיכונית", "מוזיקה פופ ים תיכונית"), ("מוזיקה ערבית", "מוזיקה ערבית אמיתית"),
        ("מוזיקה יהודית", "מוזיקה יהודית"), ("שירי שבת", "שירי שבת"), ("שירים לפי מצב רוח", "שירים רגועים")]
    @State private var picked: [AviTrack] = []
    @State private var pickedTitle = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("בית").font(.system(size: 34, weight: .heavy)).padding(.horizontal, 16)
                    if !m.lib.history.isEmpty {
                        Text("האזנה אחרונה").font(.title3.bold()).padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(m.lib.history.prefix(15)) { t in
                                    Button { m.play(t) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Art(t: t, size: 140)
                                            Text(t.title).font(.footnote).lineLimit(1).frame(width: 140, alignment: .leading)
                                            Text(t.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1).frame(width: 140, alignment: .leading)
                                        }
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.horizontal, 16)
                        }
                    }
                    AviVibesSection()
                    Text("תחנות לפי סגנון").font(.title3.bold()).padding(.horizontal, 16)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(moods, id: \.0) { mood in
                            Button { run(mood) } label: {
                                Text(mood.0).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 80)
                                    .background(LinearGradient(colors: [aviRed, Color(hex: 0xFF7A59)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                    if busy { ProgressView().frame(maxWidth: .infinity) }
                    if !picked.isEmpty {
                        Text(pickedTitle).font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(picked) { t in TrackRow(t: t, list: picked).padding(.horizontal, 16) }
                    }
                }
                .padding(.bottom, 90)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onExit) { Label("חיים שלי", systemImage: "square.grid.2x2") }.tint(aviRed)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .aviDestinations()
        }
    }
    private func run(_ mood: (String, String)) {
        busy = true; pickedTitle = mood.0
        Task {
            let r = await AviAPI.search(mood.1)
            picked = Array(r.filter { $0.dur > 60 && $0.dur < 600 }.prefix(30))
            busy = false
        }
    }
}

struct AviLibraryView: View {
    @EnvironmentObject var m: AviModel
    @State private var seg = 0
    @State private var newPL = false
    @State private var plName = ""
    @AppStorage("aviPlaylistSort") private var sortMode: AviPlaylistSort = .dateAdded
    @AppStorage("aviLibraryGrid") private var gridMode = false

    private var sortedPlaylists: [AviPlaylist] {
        switch sortMode {
        case .name: return m.lib.playlists.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        case .dateAdded: return m.lib.playlists.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        case .lastPlayed: return m.lib.playlists.sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
        case .dateUpdated: return m.lib.playlists.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
        case .type: return m.lib.playlists   // one type exists today; the item stays for parity
        }
    }
    var body: some View {
        NavigationStack {
            VStack {
                NavigationLink { AviImportView() } label: {
                    HStack {
                        Text("ייבוא פלייליסט מיוטיוב").font(.headline).foregroundStyle(aviRed)
                        Spacer()
                        Image(systemName: "chevron.left").foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16)
                }
                NavigationLink { AviJoinSheet() } label: {
                    HStack {
                        Text("הצטרפות לפלייליסט עם קוד").font(.headline).foregroundStyle(aviRed)
                        Spacer()
                        Image(systemName: "chevron.left").foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 16)
                }
                Picker("", selection: $seg) { Text("פלייליסטים").tag(0); Text("אהובים").tag(1); Text("היסטוריה").tag(2) }
                    .pickerStyle(.segmented).padding(.horizontal, 16)
                    .toolbar { ToolbarItem(placement: .navigationBarLeading) { NavigationLink { StatsView() } label: { Image(systemName: "chart.bar.fill") } } }
                if seg == 0 {
                    HStack {
                        Menu {
                            ForEach(AviPlaylistSort.allCases, id: \.self) { s in
                                Button { sortMode = s } label: {
                                    if s == sortMode { Label(s.label, systemImage: "checkmark") } else { Text(s.label) }
                                }
                            }
                        } label: { Text("מיון").font(.subheadline.weight(.semibold)).foregroundStyle(aviRed) }
                        Spacer()
                        Button { gridMode.toggle() } label: {
                            Image(systemName: gridMode ? "list.bullet" : "square.grid.2x2").foregroundStyle(.secondary)
                        }
                    }.padding(.horizontal, 16)
                }
                List {
                    if seg == 0 {
                        if gridMode {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                                ForEach(sortedPlaylists) { p in
                                    NavigationLink(value: p.id) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Image(systemName: "music.note.list").font(.title).foregroundStyle(aviRed)
                                                .frame(maxWidth: .infinity).frame(height: 90)
                                                .background(Color(.secondarySystemBackground))
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            Text(p.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                            Text("\(p.tracks.count) שירים").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.horizontal, 16)
                        } else {
                            ForEach(sortedPlaylists) { p in
                                NavigationLink(value: p.id) {
                                    HStack { Image(systemName: "music.note.list").foregroundStyle(aviRed)
                                        VStack(alignment: .leading) { Text(p.name); Text("\(p.tracks.count) שירים").font(.caption).foregroundStyle(.secondary) } }
                                }
                            }
                            .onDelete { idx in idx.map { sortedPlaylists[$0].id }.forEach { m.deletePlaylist($0) } }
                        }
                        if m.lib.playlists.isEmpty { Text("עוד אין פלייליסטים").foregroundStyle(.secondary) }
                    } else {
                        let items = seg == 1 ? m.lib.liked : m.lib.history
                        if items.isEmpty { Text(seg == 1 ? "עוד אין שירים אהובים" : "עוד אין היסטוריה").foregroundStyle(.secondary) }
                        ForEach(items) { t in TrackRow(t: t, list: [t]) }
                    }
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
            }
            .navigationTitle("ספריה")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { newPL = true } label: { Image(systemName: "plus") }.tint(aviRed) } }
            .alert("פלייליסט חדש", isPresented: $newPL) {
                TextField("שם", text: $plName)
                Button("צור") { let n = plName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { m.createPlaylist(n) }; plName = "" }
                Button("ביטול", role: .cancel) { plName = "" }
            }
            .navigationDestination(for: Int.self) { PlaylistView(id: $0) }
            .aviDestinations()
        }
    }
}

struct PlaylistView: View {
    @EnvironmentObject var m: AviModel
    let id: Int
    @State private var showShare = false
    var body: some View {
        let p = m.lib.playlists.first { $0.id == id }
        List {
            if let p {
                if let f = p.tracks.first {
                    HStack(spacing: 12) {
                        Button { m.markPlaylistPlayed(id); m.play(f, in: p.tracks) } label: { Label("נגן", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 10).foregroundStyle(.white).background(aviRed).clipShape(RoundedRectangle(cornerRadius: 10)) }
                        Button { m.markPlaylistPlayed(id); let s = p.tracks.shuffled(); m.play(s[0], in: s) } label: { Label("ערבב", systemImage: "shuffle").frame(maxWidth: .infinity).padding(.vertical, 10).foregroundStyle(aviRed).background(aviRed.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10)) }
                    }.buttonStyle(.plain).listRowSeparator(.hidden)
                    Button { showShare = true } label: {
                        HStack {
                            Text("שיתוף הפלייליסט עם קוד").font(.subheadline.weight(.semibold)).foregroundStyle(aviRed)
                            Spacer()
                            Image(systemName: "chevron.left").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    Text(playlistSummary(p))
                        .font(.caption).foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
                ForEach(p.tracks) { t in TrackRow(t: t, list: p.tracks) }
                    .onMove { m.moveInPlaylist(id, from: $0, to: $1) }
                    .onDelete { idx in idx.map { p.tracks[$0] }.forEach { m.remove($0, fromPlaylist: id) } }
                if p.tracks.isEmpty { Text("הפלייליסט ריק. הוסף שירים מתפריט ⋯ בכל שיר.").foregroundStyle(.secondary) }
            }
        }
        .listStyle(.plain)
        .navigationTitle(p?.name ?? "")
        .sheet(isPresented: $showShare) { if let p { AviShareSheet(name: p.name, tracks: p.tracks) } }
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
    }
    private func playlistSummary(_ p: AviPlaylist) -> String {
        let known = p.tracks.filter { $0.dur > 0 }
        let total = known.reduce(0) { $0 + $1.dur }
        guard total > 0 else { return "\(p.tracks.count) שירים" }
        let h = total / 3600, mnt = (total % 3600) / 60
        let time = h > 0 ? "\(h) שעות ו-\(mnt) דקות" : "\(max(mnt, 1)) דקות"
        return "\(p.tracks.count) שירים · \(time)" + (known.count < p.tracks.count ? " (משך משוער)" : "")
    }

}

// "חדש": genre tiles, each opens a 30-song list for that style.
struct AviBrowse: View {
    @EnvironmentObject var m: AviModel
    static let tiles: [(String, String)] = [
        ("מוזיקה ים תיכונית", "מוזיקה פופ ים תיכונית"), ("מוזיקה ערבית", "מוזיקה ערבית אמיתית"),
        ("מוזיקה יהודית", "מוזיקה יהודית"), ("שירי שבת", "שירי שבת"), ("מוזיקה עברית", "מוזיקה עברית להיטים"),
        ("חסידי", "ניגוני חסידות"), ("פיוטים", "פיוטים ובקשות"), ("רגוע", "שירים רגועים"),
        ("אנרגטי", "שירים אנרגטיים"), ("נוסטלגיה", "להיטי שנות ה-90 עברית"), ("ריצה ואימון", "שירי ריצה ואימון"), ("לימודים", "מוזיקה ללימודים")]
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(Array(Self.tiles.enumerated()), id: \.offset) { i, tile in
                        NavigationLink(value: GenreRef(title: tile.0, query: tile.1)) {
                            Text(tile.0).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 90)
                                .background(LinearGradient(colors: [AviBrowse.hue(i), AviBrowse.hue(i).opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }.buttonStyle(.plain)
                    }
                }.padding(16).padding(.bottom, 90)
            }
            .navigationTitle("חדש")
            .navigationDestination(for: GenreRef.self) { GenreView(ref: $0) }
            .aviDestinations()
        }
    }
    static func hue(_ i: Int) -> Color {
        [Color(hex: 0xFA2D48), Color(hex: 0xE0662B), Color(hex: 0x8E44AD), Color(hex: 0x2C7BE5), Color(hex: 0x16A085),
         Color(hex: 0xC0392B), Color(hex: 0x34495E), Color(hex: 0x27AE60), Color(hex: 0xF39C12), Color(hex: 0x7F8C8D),
         Color(hex: 0xD35400), Color(hex: 0x2980B9)][i % 12]
    }
}
struct GenreRef: Hashable { let title: String; let query: String }
struct GenreView: View {
    @EnvironmentObject var m: AviModel
    let ref: GenreRef
    @State private var songs: [AviTrack] = []
    @State private var busy = true
    var body: some View {
        List {
            if busy { ProgressView().frame(maxWidth: .infinity) }
            if let f = songs.first {
                Button { m.play(f, in: songs) } label: { Label("נגן הכל", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 10).foregroundStyle(.white).background(aviRed).clipShape(RoundedRectangle(cornerRadius: 10)) }
                    .buttonStyle(.plain).listRowSeparator(.hidden)
            }
            ForEach(songs) { t in TrackRow(t: t, list: songs) }
        }
        .listStyle(.plain).navigationTitle(ref.title)
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
        .task {
            // 30 songs, many singers (no cap per artist), no covers/karaoke
            let r = await AviAPI.search(ref.query)
            let bad = ["karaoke", "קריוקי", "instrumental", "cover", "קאבר"]
            songs = Array(r.filter { t in t.dur > 90 && t.dur < 600 && !bad.contains { t.title.lowercased().contains($0) } }.prefix(30))
            busy = false
        }
    }
}

// "רדיו": stations seeded from what he listened to; each plays the seed, then similar songs.
struct AviRadio: View {
    @EnvironmentObject var m: AviModel
    var seeds: [AviTrack] {
        var seen = Set<String>(); var out: [AviTrack] = []
        for t in m.lib.liked + m.lib.history where seen.insert(AviAPI.norm(t.artist)).inserted { out.append(t) }
        return Array(out.prefix(12))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                if seeds.isEmpty {
                    Text("הרדיו נבנה מהשירים שאתה מאזין להם. נגן כמה שירים ותחנות יופיעו כאן.")
                        .foregroundStyle(.secondary).padding(24)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(seeds) { t in
                        Button { m.station(from: t) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Art(t: t, size: 150)
                                Text("תחנת \(t.artist)").font(.subheadline.bold()).lineLimit(1)
                                Text("על בסיס \(t.title)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }.padding(16).padding(.bottom, 90)
            }
            .navigationTitle("רדיו")
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var m: AviModel
    var open: () -> Void
    var body: some View {
        if let t = m.current {
            HStack(spacing: 12) {
                Button(action: open) {
                    HStack(spacing: 12) {
                        Art(t: t, size: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text(m.message ?? (m.loading ? "טוען…" : t.artist)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { m.toggle() } label: { Image(systemName: m.isPlaying ? "pause.fill" : "play.fill").font(.title2) }
                Button { m.next() } label: { Image(systemName: "forward.fill").font(.title3) }
            }
            .foregroundStyle(.primary).padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 10)
        }
    }
}

struct FullPlayer: View {
    @EnvironmentObject var m: AviModel
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var scrub: Double? = nil
    @State private var dest: AviDest? = nil

    private func fmt(_ s: Double) -> String {
        let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60)
    }
    var body: some View {
        VStack(spacing: 20) {
            Capsule().fill(Color.gray.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 8)
            if let t = m.current {
                Spacer(minLength: 0)
                Art(t: t, size: 300).shadow(radius: 16, y: 8).scaleEffect(m.isPlaying ? 1 : 0.88)
                    .animation(.spring(response: 0.4), value: m.isPlaying)
                Spacer(minLength: 0)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.title).font(.system(size: 22, weight: .bold)).lineLimit(2)
                        Text(t.artist).font(.system(size: 18)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { m.toggleLike(t) } label: {
                        Image(systemName: m.isLiked(t) ? "heart.fill" : "heart").font(.title2).foregroundStyle(aviRed)
                    }
                }.padding(.horizontal, 28)
                if let msg = m.message { Text(msg).font(.callout).foregroundStyle(aviRed).padding(.horizontal, 28) }
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { scrub ?? m.position }, set: { scrub = $0 }),
                           in: 0...max(m.duration, 1)) { editing in
                        if !editing, let s = scrub { m.seek(s); scrub = nil }
                    }.tint(.gray)
                    HStack { Text(fmt(scrub ?? m.position)); Spacer(); Text(fmt(m.duration)) }
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 28).environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 44) {
                    AviHoldSeek(direction: -1, image: "backward.fill")   // seek-hold.js: tap = previous song, hold = scrub back
                    Button { m.toggle() } label: {
                        Image(systemName: m.loading ? "ellipsis.circle" : (m.isPlaying ? "pause.fill" : "play.fill")).font(.system(size: 46))
                    }
                    AviHoldSeek(direction: 1, image: "forward.fill")     // seek-hold.js: tap = next song, hold = scrub forward
                }.foregroundStyle(.primary)
                HStack(spacing: 26) {
                    Menu {
                        ForEach([15, 30, 60], id: \.self) { mins in Button("\(mins) דקות") { m.setSleep(minutes: mins) } }
                        if m.sleepAt != nil { Button("בטל טיימר", role: .destructive) { m.setSleep(minutes: nil) } }
                    } label: { Image(systemName: m.sleepAt == nil ? "moon" : "moon.fill").font(.title3) }
                    Spacer()
                    Button { showLyrics = true } label: { Image(systemName: "quote.bubble").font(.title3) }
                    Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3) }
                    AviRoutePicker().frame(width: 28, height: 28)
                    Menu {
                        Button { Task { if let a = await AviNav.album(for: t) { dest = .album(a) } else { m.flash("לא נמצא אלבום מדויק לשיר") } } } label: { Label("מעבר לאלבום", systemImage: "square.stack") }
                        Button { Task { if let a = await AviNav.artist(for: t) { dest = .artist(a) } else { m.flash("לא נמצא אומן מדויק") } } } label: { Label("מעבר לאומן", systemImage: "music.mic") }
                    } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                }
                .padding(.horizontal, 28).foregroundStyle(.secondary)
                Spacer(minLength: 8)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showLyrics) { LyricsView() }
        .sheet(item: $dest) { AviDestSheet(d: $0) }
    }
}

struct QueueView: View {
    @EnvironmentObject var m: AviModel
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Button { m.cycleRepeat() } label: {
                        Text(m.repeatMode == .one ? "חזרה על השיר" : "חזרה על הרשימה")
                            .chipStyle(active: m.repeatMode != .off)
                    }
                    Button { m.toggleShuffle() } label: {
                        Text("נגינה אקראית").chipStyle(active: m.shuffleOn)
                    }
                }.padding(.top, 4)
                List {
                ForEach(Array(m.queue.enumerated()), id: \.offset) { i, t in
                    Button { m.jump(to: i) } label: {
                        HStack { Art(t: t, size: 40)
                            VStack(alignment: .leading) { Text(t.title).lineLimit(1); Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            Spacer()
                            if i == m.index { Image(systemName: "speaker.wave.2.fill").foregroundStyle(aviRed) }
                        }
                    }.buttonStyle(.plain)
                    .deleteDisabled(i == m.index) // current song is not deletable; shown dimmed in edit mode
                }
                .onMove { m.moveQueue(from: $0, to: $1) }
                .onDelete { m.removeFromQueue(at: $0) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("נקה") { m.clearQueue() }.tint(aviRed).disabled(m.queue.count <= 1) }
                ToolbarItem(placement: .topBarTrailing) { EditButton().tint(aviRed) }
            }
            .listStyle(.plain).navigationTitle("תור")
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

private extension Text {
    func chipStyle(active: Bool) -> some View {
        self.font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? .white : .primary)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(active ? aviRed : Color(.secondarySystemBackground))
            .clipShape(Capsule())
    }
}

// G28: library sort menu (ref #43). Order matches Apple Music's menu.
enum AviPlaylistSort: Int, CaseIterable {
    case type = 0, dateUpdated, lastPlayed, dateAdded, name
    var label: String {
        switch self {
        case .type: return "סוג הפלייליסט"; case .dateUpdated: return "תאריך עדכון"
        case .lastPlayed: return "תאריך הפעלה אחרון"; case .dateAdded: return "תאריך הוספה"; case .name: return "שם"
        }
    }
}
