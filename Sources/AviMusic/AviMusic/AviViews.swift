import SwiftUI

let aviRed = Color(hex: 0xFA2D48)

private struct AviPlayerPresenter: ViewModifier {
    @Binding var showFull: Bool
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $showFull) { FullPlayer() }   // G66: native fullScreenCover slide only, no zoom
    }
}

struct AviRoot: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    @State private var tab = UserDefaults.standard.integer(forKey: "aviTab") // aviTab key exists only in CI screenshot runs
    @State private var showFull = false
    @StateObject private var chrome = AviChromeState()
    @Environment(\.scenePhase) private var scenePhase   // G77: was referenced below but never declared in this overlay (the builder's copy must have added it)

    // G77 (user 17:29, via main): ONE custom chrome on every iOS - the system tab bar + bottom accessory
    // (AviRootNative, iOS 26+) could not produce Apple's layout (collapsed = home orb / mini / search orb;
    // the magnifier got squeezed into the mini, button order reversed). AviRootNative.swift is no longer
    // referenced; the builder can delete the file.
    var body: some View {
        customRoot
        .environmentObject(chrome)
        .animation(.easeInOut(duration: 0.2), value: tab)
        // G63: "הוספת שירים לתור" in the queue closes the player and lands on the search tab
        .onReceive(NotificationCenter.default.publisher(for: .aviOpenSearch)) { _ in showFull = false; tab = 4 }
        // G70: every exit to background saves the current song + queue + position (user 07:52), even when paused.
        // G76: returning to the foreground re-checks the recommendation slot (06/15/18 Asia/Jerusalem).
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { m.captureResumeNow() }
            else if phase == .active { AviHomeFreezeStore.shared.refreshIfNeeded(liked: m.lib.liked, history: m.lib.history) }
        }
    }

    private var customRoot: some View {
        TabView(selection: $tab) {
            AviHomeApple(onExit: onExit).toolbar(.hidden, for: .tabBar).tag(0)
            AviBrowse().toolbar(.hidden, for: .tabBar).tag(1)
            PodcastsTab().toolbar(.hidden, for: .tabBar).tag(2)
            AviLibraryView().toolbar(.hidden, for: .tabBar).tag(3)
            AviSearchB().toolbar(.hidden, for: .tabBar).tag(4)
        }
        .tint(aviRed)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // G77: scrolled down = three separate pieces (tab orb | mini | search orb); at rest = mini over the row of 5
            Group {
                if chrome.minimized {
                    AviCollapsedChrome(tab: $tab) { showFull = true }
                } else {
                    VStack(spacing: 8) {
                        if m.current != nil { MiniPlayer { showFull = true } }
                        AviFloatingTabBar(tab: $tab)
                    }
                }
            }
            .background(alignment: .bottom) { AviChromeVeil() }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: chrome.minimized)
        }
        .modifier(AviPlayerPresenter(showFull: $showFull))
        .overlay(alignment: .bottom) { AviToast().padding(.bottom, 190).allowsHitTesting(false) }
        .animation(.easeInOut(duration: 0.2), value: m.toast)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

struct Art: View {
    let t: AviTrack
    var size: CGFloat
    var drift = false   // G62: slow Ken Burns pan+zoom (home cards; user 00:08)
    var body: some View {
        AsyncImage(url: t.thumb) { ph in
            switch ph {
            case .success(let i): i.resizable().aspectRatio(contentMode: .fill).scaleEffect(4.0 / 3.0)
            default: AviTheme.placeholder.overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
            }
        }
        .aviDrift(active: drift)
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
                AviSongMenu(t: t) { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 32, height: 32) }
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
                                            Art(t: t, size: 140, drift: true)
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

struct AviPlaylistsScreen: View {
    @EnvironmentObject var m: AviModel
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
                List {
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
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
            }
        .navigationTitle("פלייליסטים")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { newPL = true } label: { Image(systemName: "plus") }.tint(aviRed) } }
            .alert("פלייליסט חדש", isPresented: $newPL) {
                TextField("שם", text: $plName)
                Button("צור") { let n = plName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { m.createPlaylist(n) }; plName = "" }
                Button("ביטול", role: .cancel) { plName = "" }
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
                    AviCollectionHeader(coverURL: f.thumb, title: p.name, subtitle: "", info: playlistSummary(p),
                        onPlay: { m.markPlaylistPlayed(id); m.play(f, in: p.tracks) },
                        onShuffle: { m.markPlaylistPlayed(id); let s = p.tracks.shuffled(); m.play(s[0], in: s) })
                    .listRowSeparator(.hidden)
                    Button { showShare = true } label: {
                        HStack {
                            Text("שיתוף הפלייליסט עם קוד").font(.subheadline.weight(.semibold)).foregroundStyle(aviRed)
                            Spacer()
                            Image(systemName: "chevron.left").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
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
    @EnvironmentObject private var chrome: AviChromeState
    static let tiles: [(String, String)] = [
        ("מוזיקה ים תיכונית", "מוזיקה פופ ים תיכונית"), ("מוזיקה ערבית", "מוזיקה ערבית אמיתית"),
        ("מוזיקה יהודית", "מוזיקה יהודית"), ("שירי שבת", "שירי שבת"), ("מוזיקה עברית", "מוזיקה עברית להיטים"),
        ("חסידי", "ניגוני חסידות"), ("פיוטים", "פיוטים ובקשות"), ("רגוע", "שירים רגועים"),
        ("אנרגטי", "שירים אנרגטיים"), ("נוסטלגיה", "להיטי שנות ה-90 עברית"), ("ריצה ואימון", "שירי ריצה ואימון"), ("לימודים", "מוזיקה ללימודים")]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AviScrollProbe()
                    AviNewHero()
                    Text("עיון לפי סגנון").font(.system(size: 22, weight: .bold)).padding(.horizontal, 16)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(Array(Self.tiles.enumerated()), id: \.offset) { i, tile in
                            NavigationLink(value: GenreRef(title: tile.0, query: tile.1)) {
                                Text(tile.0).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 90)
                                    .background(LinearGradient(colors: [AviBrowse.hue(i), AviBrowse.hue(i).opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }.padding(16)
                }.padding(.bottom, 90)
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
    @EnvironmentObject var chrome: AviChromeState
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
                Button { m.toggle() } label: { Image(systemName: m.isPlaying ? "pause.fill" : "play.fill").font(.title2).contentTransition(.symbolEffect(.replace)) }.buttonStyle(AviPressStyle(scale: 0.9))
                Button { m.next() } label: { Image(systemName: "forward.fill").font(.title3) }
            }
            .foregroundStyle(.primary).padding(.horizontal, 14).padding(.vertical, 8)
            .padding(.horizontal, 16)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
            .padding(.horizontal, 20)
        }
    }
}


// G77 (user 17:29, via main; mock mini2_action): scrolled-down chrome = THREE separate floating pieces like
// Apple Music: the selected tab's circle at the right, the mini-player capsule in the middle (cover, name,
// artist, pause, skip - skip left-most as in Apple's RTL), and a separate search circle at the left.
struct AviCollapsedChrome: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject var chrome: AviChromeState
    @Binding var tab: Int
    var open: () -> Void
    private var orb: some View { Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1) }
    var body: some View {
        HStack(spacing: 10) {
            Button { chrome.minimized = false } label: {   // the selected tab's orb; tap restores the full bar
                Image(systemName: aviTabItems.first { $0.0 == tab }?.2 ?? "house.fill")
                    .font(.system(size: 19, weight: .semibold)).foregroundStyle(aviRed)
                    .frame(width: 48, height: 48).contentShape(Circle())
            }.buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .overlay(orb)
            if let t = m.current {
                HStack(spacing: 10) {
                    Button(action: open) {
                        HStack(spacing: 10) {
                            Art(t: t, size: 36)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(t.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(t.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { m.toggle() } label: { Image(systemName: m.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20)) }
                    Button { m.next() } label: { Image(systemName: "forward.fill").font(.system(size: 17)) }   // left-most in RTL, like Apple
                }
                .foregroundStyle(.primary).padding(.horizontal, 12).padding(.vertical, 7)
                .frame(maxWidth: .infinity).layoutPriority(1)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
            }
            // G77/mock3: opens the search page (never the keyboard); a second tap while already there focuses the field
            Button { if tab == 4 { NotificationCenter.default.post(name: .aviFocusSearchField, object: nil) } else { tab = 4 } } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(tab == 4 ? aviRed : Color.primary.opacity(0.85))
                    .frame(width: 48, height: 48).contentShape(Circle())
            }.buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .overlay(orb)
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .padding(.horizontal, 20).padding(.bottom, 6)
    }
}


// G63: QueueView moved to AviQueue.swift - an Apple-style page over the player (user approved the mock 00:18).
private extension Image {
    func chipIcon(active: Bool) -> some View {
        self.font(.system(size: 16, weight: .semibold))
            .foregroundStyle(active ? .white : .primary)
            .frame(width: 48, height: 40)
            .background(active ? aviRed : Color(.tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private extension Text {
    func chipStyle(active: Bool) -> some View {
        self.font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? .white : .primary)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(active ? aviRed : Color(.tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
