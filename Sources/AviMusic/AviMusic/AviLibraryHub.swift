import SwiftUI

// G29: library as an Apple Music category list (ref #43), user-approved 12:10 ("יש אישור").
// Rows: פלייליסטים, אמנים, אלבומים, שירים, במיוחד עבורך. The downloads row from the mock is
// REMOVED (downloads are out of scope). Favorites + history live under שירים, with an A-Z rail.
// SwiftUI layer, outside the KAT set. Uncompiled.

enum AviLibCat: Hashable { case playlists, artists, albums, songs, forYou }

struct AviLibraryView: View {
    @EnvironmentObject var m: AviModel
    private let rows: [(AviLibCat, String, String)] = [
        (.playlists, "פלייליסטים", "music.note.list"), (.artists, "אמנים", "music.mic"),
        (.albums, "אלבומים", "square.stack"), (.songs, "שירים", "music.note"),
        (.forYou, "במיוחד עבורך", "sparkles")]
    var body: some View {
        NavigationStack {
            List {
                ForEach(rows, id: \.0) { r in
                    NavigationLink(value: r.0) {
                        Label { Text(r.1).font(.title3) } icon: { Image(systemName: r.2).foregroundStyle(aviRed) }.padding(.vertical, 6)
                    }
                }
                AviRecentGrid().listRowSeparator(.hidden).listRowInsets(EdgeInsets())
            }
            .listStyle(.plain)
            .navigationTitle("ספריה")
            .toolbar { ToolbarItem(placement: .navigationBarLeading) { NavigationLink { StatsView() } label: { Image(systemName: "chart.bar.fill") } } }
            .navigationDestination(for: AviLibCat.self) { c in
                switch c {
                case .playlists: AviPlaylistsScreen()
                case .artists: AviLibArtists()
                case .albums: AviLibAlbums()
                case .songs: AviLibSongs()
                case .forYou: AviLibForYou()
                }
            }
            .navigationDestination(for: Int.self) { PlaylistView(id: $0) }
            .aviDestinations()
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
        }
    }
}

private func uniqueByArtist(_ ts: [AviTrack]) -> [AviTrack] {
    var seen = Set<String>(); return ts.filter { seen.insert(AviAPI.norm($0.artist)).inserted && !$0.artist.isEmpty }
}

struct AviLibArtists: View {
    @EnvironmentObject var m: AviModel
    @State private var dest: AviDest?
    var body: some View {
        let ts = uniqueByArtist(m.lib.liked + m.lib.history)
        List {
            if ts.isEmpty { Text("אמנים יופיעו כאן מהשירים שתאהב ותשמיע").foregroundStyle(.secondary) }
            ForEach(ts) { t in
                Button { Task { if let a = await AviNav.artist(for: t) { dest = .artist(a) } else { m.flash("לא נמצא אומן מדויק") } } } label: {
                    HStack { Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(.secondary); Text(t.artist); Spacer(); Image(systemName: "chevron.left").foregroundStyle(.secondary) }
                }.buttonStyle(.plain)
            }
        }
        .listStyle(.plain).navigationTitle("אמנים")
        .sheet(item: $dest) { AviDestSheet(d: $0) }
    }
}

// Albums: only exact-membership albums (AviNav.album), resolved for the 12 most recent distinct artists.
struct AviLibAlbums: View {
    @EnvironmentObject var m: AviModel
    @State private var albums: [AviAlbumRef] = []
    @State private var busy = true
    var body: some View {
        List {
            if busy { ProgressView().frame(maxWidth: .infinity) }
            if !busy && albums.isEmpty { Text("אלבומים יופיעו כאן מהשירים ששמעת").foregroundStyle(.secondary) }
            ForEach(albums) { a in NavigationLink { AlbumView(ref: a) } label: { Text(a.title) } }
        }
        .listStyle(.plain).navigationTitle("אלבומים")
        .task {
            var found: [AviAlbumRef] = []; var ids = Set<String>()
            for t in uniqueByArtist(m.lib.liked + m.lib.history).prefix(12) {
                if let a = await AviNav.album(for: t), ids.insert(a.id).inserted { found.append(a); albums = found }
            }
            busy = false
        }
    }
}

// Songs: favorites + history segments, grouped by first letter, with an A-Z rail.
struct AviLibSongs: View {
    @EnvironmentObject var m: AviModel
    @State private var seg = 0
    private func letter(_ t: AviTrack) -> String {
        let c = t.title.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "#"
        return c.rangeOfCharacter(from: .letters) != nil ? c : "#"
    }
    var body: some View {
        let items = seg == 0 ? m.lib.liked : m.lib.history
        let groups = Dictionary(grouping: items, by: letter)
        let keys = groups.keys.sorted()
        VStack {
            Picker("", selection: $seg) { Text("אהובים").tag(0); Text("היסטוריה").tag(1) }
                .pickerStyle(.segmented).padding(.horizontal, 16)
            AviSongsPills(items: items)
            ScrollViewReader { proxy in
                ZStack(alignment: .leading) {
                    List {
                        if items.isEmpty { Text(seg == 0 ? "עוד אין שירים אהובים" : "עוד אין היסטוריה").foregroundStyle(.secondary) }
                        ForEach(keys, id: \.self) { k in
                            Section(k) { ForEach(groups[k] ?? []) { t in TrackRow(t: t, list: [t]) } }.id(k)
                        }
                    }.listStyle(.plain)
                    if keys.count > 3 {
                        VStack(spacing: 2) {
                            ForEach(keys, id: \.self) { k in
                                Button { withAnimation { proxy.scrollTo(k, anchor: .top) } } label: { Text(k).font(.system(size: 11, weight: .semibold)).foregroundStyle(aviRed).frame(width: 22, height: 16) }
                            }
                        }.padding(.leading, 2)
                    }
                }
            }
        }
        .navigationTitle("שירים")
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
    }
}

// For you: songs similar to the most recent play (AviAPI.related), minus what is already in the library.
struct AviLibForYou: View {
    @EnvironmentObject var m: AviModel
    @State private var recs: [AviTrack] = []
    @State private var busy = true
    var body: some View {
        List {
            if busy { ProgressView().frame(maxWidth: .infinity) }
            if !busy && recs.isEmpty { Text("השמע כמה שירים ונציע לך המשך").foregroundStyle(.secondary) }
            ForEach(recs) { t in TrackRow(t: t, list: recs) }
        }
        .listStyle(.plain).navigationTitle("במיוחד עבורך")
        .task {
            if let seed = m.lib.history.first {
                let known = Set((m.lib.liked + m.lib.history).map { $0.id })
                recs = await AviAPI.related(to: seed).filter { !known.contains($0.id) }
            }
            busy = false
        }
    }
}
