import SwiftUI

struct Cover: View {
    let url: URL?
    var size: CGFloat
    var round = false
    var drift = false   // G62: slow Ken Burns pan+zoom inside the frame (home/search cards; user 00:08)
    var body: some View {
        AsyncImage(url: url) { ph in
            switch ph {
            case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
            default: AviTheme.placeholder.overlay(Image(systemName: round ? "person.fill" : "square.stack").foregroundStyle(.secondary))
            }
        }
        .aviDrift(active: drift)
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
                Text(title).font(.title3.bold()).padding(.horizontal, 16).aviFadeIn()
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { a in
                            NavigationLink(value: a) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Cover(url: a.thumb, size: 150, drift: true)
                                    Text(a.title).font(.footnote).lineLimit(2).frame(width: 150, alignment: .leading)
                                    Text(a.year.isEmpty ? a.artistName : a.year).font(.caption2).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.aviPress)
                        }
                    }.padding(.horizontal, 16).scrollTargetLayout()
                }.scrollTargetBehavior(.viewAligned).aviFadeIn()
            }
        }
    }
}

// G41: ArtistView replaced by AviArtistPage.swift (same struct name/signature).

// G53: AlbumView lives in AviAlbumPage.swift.

extension View {
    func aviDestinations() -> some View {
        // G61: zoom destinations join only where a stack set .aviZoomNS (home); elsewhere they are a no-op.
        self.navigationDestination(for: AviArtist.self) { ArtistView(artist: $0).aviZoomDestination(id: "artist-\($0.id)") }
            .navigationDestination(for: AviAlbumRef.self) { AlbumView(ref: $0).aviZoomDestination(id: "album-\($0.id)") }
    }
}

struct AviSearchB: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    @State private var q = ""
    @State private var songs: [AviTrack] = []
    @State private var artists: [AviArtist] = []
    @State private var albums: [AviAlbumRef] = []
    @State private var busy = false
    @State private var searched = false
    @State private var lyricHits: [AviLyricHit] = []
    @State private var lyricQuery = ""
    @State private var filter: AviSearchFilter = .all
    @FocusState private var fieldFocused: Bool   // G69: the only focus path is an explicit tap on the field

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AviScrollProbe()
                    // G69 (user 07:52): custom top field replaces .searchable. Entering the search page must NEVER
                    // raise the keyboard (the system auto-activated .searchable on tab entry); the field lives at the
                    // top of the page and focuses only when tapped. Styled like Apple's capsule field.
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(.secondary)
                        TextField("שירים, אמנים, אלבומים", text: $q)
                            .focused($fieldFocused)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onSubmit { let s = q.trimmingCharacters(in: .whitespaces); if !s.isEmpty { runSearch(s) } }
                        if !q.isEmpty {
                            Button { q = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary) }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 9)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 16)
                    if !searched { AviSearchHome { s in q = s; runSearch(s) } }
                    if searched && (!songs.isEmpty || !albums.isEmpty || !artists.isEmpty) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(AviSearchFilter.allCases, id: \.self) { f in
                                    Button { filter = f } label: { Text(f.label).searchChip(active: filter == f) }
                                }
                            }.padding(.horizontal, 16)
                        }.animation(.easeInOut(duration: 0.15), value: filter)
                    }
                    if busy { ProgressView().frame(maxWidth: .infinity).transition(.opacity) }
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
                }.padding(.bottom, 190)
            }
            .navigationTitle("חיפוש")
            .aviTracksScroll(chrome)
            .onChange(of: q) { if $0.isEmpty { searched = false; songs = []; artists = []; albums = []; lyricHits = [] } }
            .aviDestinations()
        }
    }
    private func runSearch(_ s: String) {
        AviSearchHome.remember(s)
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
