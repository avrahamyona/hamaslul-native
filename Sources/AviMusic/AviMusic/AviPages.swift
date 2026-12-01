import SwiftUI

struct Cover: View {
    let url: URL?
    var size: CGFloat
    var round = false
    var body: some View {
        AsyncImage(url: url) { ph in
            switch ph {
            case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
            default: Color(white: 0.92).overlay(Image(systemName: round ? "person.fill" : "square.stack").foregroundStyle(.gray))
            }
        }
        .frame(width: size, height: size).clipped()
        .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
    }
}

struct ReleaseShelf: View {
    let title: String
    let items: [AviAlbumRef]
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title3.bold()).padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { a in
                            NavigationLink(value: a) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Cover(url: a.thumb, size: 150)
                                    Text(a.title).font(.footnote).lineLimit(2).frame(width: 150, alignment: .leading)
                                    Text(a.year.isEmpty ? a.artistName : a.year).font(.caption2).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                }
            }
        }
    }
}

struct ArtistView: View {
    @EnvironmentObject var m: AviModel
    let artist: AviArtist
    @State private var songs: [AviTrack] = []
    @State private var top: [AviTrack] = []   // top-songs.js v204: play-count ranked when available
    @State private var releases: [AviAlbumRef] = []
    @State private var similar: [AviArtist] = []
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let shown = top.isEmpty ? songs : top   // fallback keeps today's search-based list
                VStack(spacing: 10) {
                    Cover(url: artist.avatar, size: 140, round: true)
                    Text(artist.name).font(.system(size: 26, weight: .heavy))
                    if !shown.isEmpty {
                        Button { m.play(shown[0], in: shown) } label: {
                            Label("נגן", systemImage: "play.fill").font(.headline).foregroundStyle(.white)
                                .padding(.horizontal, 28).padding(.vertical, 10).background(aviRed).clipShape(Capsule())
                        }
                    }
                }.frame(maxWidth: .infinity)
                if !loaded { ProgressView().frame(maxWidth: .infinity) }
                if !shown.isEmpty {
                    Text("שירים מובילים").font(.title3.bold()).padding(.horizontal, 16)
                    ForEach(shown.prefix(10)) { t in TrackRow(t: t, list: shown).padding(.horizontal, 16) }
                }
                ReleaseShelf(title: "אלבומים", items: releases.filter { $0.kind == "album" })
                ReleaseShelf(title: "סינגלים ו-EP", items: releases.filter { $0.kind != "album" })
                if !similar.isEmpty {
                    Text("אמנים דומים").font(.title3.bold()).padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(similar) { a in
                                NavigationLink(value: a) {
                                    VStack { Cover(url: a.avatar, size: 90, round: true)
                                        Text(a.name).font(.caption).lineLimit(1).frame(width: 90) }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 90)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            async let s = AviAPI.search(artist.name)
            async let r = AviAPI.releases(artist.id)
            async let sim = AviAPI.similarArtists(artist.id)
            let all = await s
            let key = AviAPI.norm(artist.name)
            // songs by this artist first (artist name match), never mixing in other artists' covers
            songs = all.filter { AviAPI.norm($0.artist).contains(key) && $0.dur > 60 && $0.dur < 900 }
            releases = await r
            top = await AviTopSongs.topSongs(artistId: artist.id, releases: releases)   // empty -> keep the search-based list
            similar = await sim
            loaded = true
        }
    }
}

struct AlbumView: View {
    @EnvironmentObject var m: AviModel
    let ref: AviAlbumRef
    @State private var detail: AviAlbumDetail?
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Cover(url: ref.thumb ?? detail?.tracks.first?.thumb, size: 240).shadow(radius: 10, y: 6)
                Text(detail?.title ?? ref.title).font(.system(size: 22, weight: .heavy)).multilineTextAlignment(.center)
                let sub = [detail?.artists.joined(separator: ", "), detail?.kind, detail?.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty { Text(sub).foregroundStyle(.secondary) }
                if let d = detail {
                    HStack(spacing: 12) {
                        Button { m.play(d.tracks[0], in: d.tracks) } label: {
                            Label("נגן", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 12)
                                .foregroundStyle(.white).background(aviRed).clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        Button { let s = d.tracks.shuffled(); m.play(s[0], in: s) } label: {
                            Label("ערבב", systemImage: "shuffle").frame(maxWidth: .infinity).padding(.vertical, 12)
                                .foregroundStyle(aviRed).background(aviRed.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }.padding(.horizontal, 16)
                    ForEach(Array(d.tracks.enumerated()), id: \.element.id) { i, t in
                        HStack(spacing: 10) {
                            Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 26)
                            Button { m.play(t, in: d.tracks) } label: {
                                HStack { Text(t.title).foregroundStyle(m.current?.id == t.id ? aviRed : .primary).lineLimit(1); Spacer()
                                    if t.dur > 0 { Text(String(format: "%d:%02d", t.dur / 60, t.dur % 60)).font(.caption).foregroundStyle(.secondary) } }
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }.padding(.horizontal, 16).padding(.vertical, 4)
                        Divider().padding(.leading, 52)
                    }
                } else if failed {
                    Text("רשימת השירים לא זמינה כרגע").foregroundStyle(.secondary)
                } else { ProgressView() }
            }
            .padding(.vertical, 16).padding(.bottom, 90)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for attempt in 0..<3 {            // the catalogue source rate-limits; retry before giving up
                if let d = await AviAPI.album(ref.id) { detail = d; return }
                try? await Task.sleep(nanoseconds: UInt64(1_000_000_000 * (attempt + 1)))
            }
            failed = true
        }
    }
}

extension View {
    func aviDestinations() -> some View {
        self.navigationDestination(for: AviArtist.self) { ArtistView(artist: $0) }
            .navigationDestination(for: AviAlbumRef.self) { AlbumView(ref: $0) }
    }
}

struct AviSearchB: View {
    @EnvironmentObject var m: AviModel
    @State private var q = ""
    @State private var songs: [AviTrack] = []
    @State private var artists: [AviArtist] = []
    @State private var albums: [AviAlbumRef] = []
    @State private var busy = false
    @State private var searched = false
    @State private var lyricHits: [AviLyricHit] = []
    @State private var lyricQuery = ""
    @State private var filter: AviSearchFilter = .all

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if searched && (!songs.isEmpty || !albums.isEmpty || !artists.isEmpty) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(AviSearchFilter.allCases, id: \.self) { f in
                                    Button { filter = f } label: { Text(f.label).searchChip(active: filter == f) }
                                }
                            }.padding(.horizontal, 16)
                        }
                    }
                    if busy { ProgressView().frame(maxWidth: .infinity) }
                    if searched && !busy && songs.isEmpty && artists.isEmpty { Text("לא נמצאו תוצאות").foregroundStyle(.secondary).padding(16) }
                    if let a = artists.first, filter.showsArtists {
                        NavigationLink(value: a) {
                            HStack(spacing: 12) {
                                Cover(url: a.avatar, size: 64, round: true)
                                VStack(alignment: .leading) { Text(a.name).font(.headline); Text("אמן").font(.caption).foregroundStyle(.secondary) }
                                Spacer(); Image(systemName: "chevron.left").foregroundStyle(.secondary)
                            }.padding(.horizontal, 16).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    if filter.showsAlbums { ReleaseShelf(title: "אלבומים", items: albums) }
                    if !lyricHits.isEmpty, filter.showsSongs {
                        Text("שירים לפי מילים").font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(Array(lyricHits.enumerated()), id: \.offset) { _, h in
                            Button {
                                Task {
                                    if let t = await AviLyricSearch.resolveTrack(h, known: m.lib.history + m.queue) {
                                        m.play(t)
                                    } else {
                                        m.flash("לא נמצאה התאמת שיר מאומתת")
                                    }
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "quote.bubble.fill")
                                        .font(.system(size: 17)).foregroundStyle(.white)
                                        .frame(width: 44, height: 44)
                                        .background(aviRed.opacity(0.85)).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(h.title).font(.headline).foregroundStyle(.primary)
                                        Text(h.artist).font(.caption).foregroundStyle(.secondary)
                                        lyricSnippet(h.line, query: lyricQuery).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    Spacer()
                                }.padding(.horizontal, 16).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    if !songs.isEmpty, filter.showsSongs {
                        Text("שירים").font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(songs) { t in TrackRow(t: t, list: [t]).padding(.horizontal, 16) }
                    }
                    if artists.count > 1, filter.showsArtists {
                        Text("אמנים נוספים").font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(artists.dropFirst().prefix(6)) { a in
                            NavigationLink(value: a) {
                                HStack(spacing: 12) { Cover(url: a.avatar, size: 44, round: true); Text(a.name); Spacer() }
                                    .padding(.horizontal, 16).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(.bottom, 90)
            }
            .navigationTitle("חיפוש")
            .searchable(text: $q, prompt: "שירים, אמנים, אלבומים")
            .onSubmit(of: .search) {
                let s = q.trimmingCharacters(in: .whitespaces)
                guard !s.isEmpty else { return }
                busy = true; searched = true
                Task {
                    async let a = AviAPI.searchArtists(s)
                    async let b = AviAPI.searchAlbums(s)
                    async let c = AviAPI.search(s)
                    async let d = AviLyricSearch.search(s, history: m.lib.history)
                    artists = await a; albums = await b; songs = await c
                    lyricHits = AviSearchRank.gateLyrics(await d, songs: songs, query: s)
                    lyricQuery = s
                    busy = false
                }
            }
            .aviDestinations()
        }
    }
}

// Lyric-hit snippet: bolds words that lyricMatch counts as anchors (lyricWords), as in the
// approved mock's bolded snippet. Pure presentation; scoring stays in AviLyricSearch.
private func lyricSnippet(_ line: String, query: String) -> Text {
    let anchors = Set(AviLyricSearch.lyricWords(query))
    let words = line.split(separator: " ").map(String.init)
    var out = Text("")
    for (i, w) in words.enumerated() {
        out = out + (i > 0 ? Text(" ") : Text(""))
        out = out + (anchors.contains(AviLyrics.normTxt(w)) ? Text(w).bold() : Text(w))
    }
    return out
}

// G27: Apple Music-style filter chips (#41/#24). Filtering hides sections in place; it never
// re-runs the search. No playlists chip: the native API has no playlist search (mock deviation).
private enum AviSearchFilter: CaseIterable {
    case all, songs, albums, artists
    var label: String {
        switch self { case .all: return "הכל"; case .songs: return "שירים"; case .albums: return "אלבומים"; case .artists: return "אמנים" }
    }
    var showsSongs: Bool { self == .all || self == .songs }
    var showsAlbums: Bool { self == .all || self == .albums }
    var showsArtists: Bool { self == .all || self == .artists }
}

private extension Text {
    func searchChip(active: Bool) -> some View {
        self.font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? .white : .primary)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(active ? aviRed : Color(.secondarySystemBackground))
            .clipShape(Capsule())
    }
}
