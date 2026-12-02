import SwiftUI
import UIKit

// G41: artist page like Apple Music (sheet #35 0:07-0:12): full-bleed photo with the name, star (add artist to library) /
// big white play / share row, "latest release" card with a + (add album to library), "שירים מובילים ›", albums, singles & EP,
// "אולי יעניין אותך" (similar artists, round photos = artist pages). Uncompiled.
// REPLACES `struct ArtistView` in AviPages.swift (delete the old one; the data loading below is the same calls).
// Not included, no data source: bio "i" button, "friends who listen", concerts, "more from" editorial shelf.

struct ArtistView: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    @ObservedObject private var stars = AviStarStore.shared
    @Environment(\.colorScheme) private var scheme
    let artist: AviArtist
    @State private var songs: [AviTrack] = []
    @State private var top: [AviTrack] = []
    @State private var releases: [AviAlbumRef] = []
    @State private var similar: [AviArtist] = []
    @State private var loaded = false
    @State private var showAllTop = false

    private var latest: AviAlbumRef? { releases.enumerated().sorted { (Int($0.element.year) ?? 0, -$0.offset) > (Int($1.element.year) ?? 0, -$1.offset) }.first?.element }   // newest year; ties keep catalogue order. Only the year exists in the data, not the day.

    @State private var tint: Color = Color(red: 0.06, green: 0.07, blue: 0.05)
    private var heroURL: URL? { artist.avatar.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "=s176", with: "=s800")) } }
    private var glass: Color { Color.white.opacity(0.22) }

    // G54: Apple artist page (mock preview-artist-v2-full, Apple video video-1a127a15 s2-18). Always dark like Apple's
    // (observed only with the phone in dark mode, ESTIMATE for light mode). Page colour = the photo's average at ~22% over black
    // (observed Apple colour about RGB 15,17,12). Uncompiled.
    @State private var scrolled = false
    private func toggleArtistStar() {
        let was = stars.isStarred(artist)
        stars.toggle(artist)
        if was { m.flash("בוצעה הסרה מהמועדפים") }
    }
    // "יצירת תחנה": the same station the home shelf builds (the artist's songs), shuffled, starts playing. Nothing is saved.
    private func startStation(_ list: [AviTrack]) {
        let q = Array(list.shuffled().prefix(30))
        if let f = q.first { m.play(f, in: q); m.flash("תחנת \(artist.name)") }
    }

    var body: some View {
        let shown = top.isEmpty ? songs : top
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                AviScrollProbe()
                Color.clear.frame(height: 0).background(GeometryReader { g in
                    Color.clear.preference(key: AviArtistScrollKey.self, value: g.frame(in: .named("artistScroll")).minY)
                })
                ZStack(alignment: .bottom) {
                    Color(white: 0.15).frame(maxWidth: .infinity).frame(height: 560)
                        .overlay {
                            AsyncImage(url: heroURL) { ph in
                                switch ph { case .success(let i): i.resizable().aspectRatio(contentMode: .fill); default: Color.clear }
                            }
                        }
                        .clipped()
                    LinearGradient(stops: [.init(color: .clear, location: 0.45), .init(color: tint.opacity(0.85), location: 0.8), .init(color: tint, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                    VStack(spacing: 16) {
                        Text(artist.name).font(.system(size: 38, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 20)
                        HStack(spacing: 24) {
                            Button { toggleArtistStar() } label: {
                                Image(systemName: stars.isStarred(artist) ? "star.fill" : "star").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                                    .frame(width: 48, height: 48).background(Circle().fill(glass))
                            }.buttonStyle(.plain)
                            Button { if let f = shown.first { m.play(f, in: shown) } } label: {
                                Image(systemName: "play.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(.black)
                                    .frame(width: 68, height: 68).background(Circle().fill(Color.white))
                            }.buttonStyle(.aviPress).disabled(shown.isEmpty)
                            // G72 (user 8:14, item 10): shuffle play next to the play button, like Apple's artist page
                            Button { let q = shown.shuffled(); if let f = q.first { m.play(f, in: q) } } label: {
                                Image(systemName: "shuffle").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                                    .frame(width: 48, height: 48).background(Circle().fill(glass))
                            }.buttonStyle(.plain).disabled(shown.isEmpty)
                        }
                    }.padding(.bottom, 10)
                }.frame(maxWidth: .infinity).frame(height: 560).clipped()

                if !loaded {
                    // G74ב: skeleton placeholders while the first load is in flight - gray blocks instead of a spinner
                    VStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.08)).frame(height: 108).padding(.horizontal, 16)
                        ForEach(0..<4, id: \.self) { _ in
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08)).frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 6) {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.08)).frame(width: 170, height: 12)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.06)).frame(width: 110, height: 10)
                                }
                                Spacer()
                            }.padding(.horizontal, 20)
                        }
                    }
                }

                if let l = latest {
                    NavigationLink(value: l) {
                        HStack(spacing: 12) {
                            Button { stars.toggle(l) } label: {
                                Image(systemName: stars.isStarred(l) ? "checkmark" : "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 36, height: 36).background(Circle().fill(glass))
                            }.buttonStyle(.plain)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("יצא לאחרונה" + (l.year.isEmpty ? "" : " · \(l.year)")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                                Text(l.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                                Text(aviKindHe(l.kind).isEmpty ? "אלבום" : aviKindHe(l.kind)).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                            }
                            Cover(url: l.thumb, size: 84)
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.1)))
                        .padding(.horizontal, 16).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }

                if !shown.isEmpty {
                    Button { showAllTop = true } label: { HStack(spacing: 4) { Text("שירים מובילים").font(.system(size: 22, weight: .bold)).foregroundStyle(.white); Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.6)); Spacer() }.contentShape(Rectangle()) }.buttonStyle(.plain).padding(.horizontal, 20)
                    ForEach(shown.prefix(5)) { t in
                        HStack(spacing: 10) {
                            AviSongMenu(t: t) { Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.7)).frame(width: 34, height: 34) }
                            Button { m.play(t, in: shown) } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(t.title).font(.system(size: 17)).foregroundStyle(.white).lineLimit(1)
                                        Text(t.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)   // Apple: album · year (not in our track data)
                                    }.frame(maxWidth: .infinity, alignment: .trailing)
                                    Art(t: t, size: 48)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }.padding(.horizontal, 20).environment(\.layoutDirection, .leftToRight)   // P1: menu on the left, text + cover on the right (RTL as in Apple Hebrew)
                    }
                }
                Spacer().frame(height: 18)
                // G95 (user 19:09, via main): every section returns, in his order; הופעות is the live shelf
                // (a live title inside the releases list), separate from the studio albums and singles.
                ReleaseShelf(title: "אלבומים ו-EP", items: releases.filter { $0.kind.lowercased() == "album" && !isLiveRelease($0.title) })
                ReleaseShelf(title: "הופעות", items: releases.filter { isLiveRelease($0.title) })
                ReleaseShelf(title: "סינגלים", items: releases.filter { $0.kind.lowercased() != "album" && !isLiveRelease($0.title) })
                if !similar.isEmpty {
                    HStack(spacing: 4) { Text("אמנים מומלצים בסגנון").font(.system(size: 22, weight: .bold)); Spacer() }.padding(.horizontal, 20)   // G95: his title (was "אולי יעניין אותך")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(similar) { a in
                                NavigationLink(value: a) {
                                    VStack(spacing: 6) { Cover(url: a.avatar, size: 110, round: true)
                                        Text(a.name).font(.system(size: 13)).lineLimit(1).frame(width: 110) }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 20)
                    }
                }
            }.padding(.bottom, 190)
        }
        .coordinateSpace(name: "artistScroll")
        .onPreferenceChange(AviArtistScrollKey.self) { y in let v = y < -430; if v != scrolled { withAnimation(.easeInOut(duration: 0.2)) { scrolled = v } } }
        .background(tint.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea(edges: .top)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if scrolled {   // Apple: the star and play move up to the top bar once the hero has scrolled away
                    HStack(spacing: 18) {
                        Button { toggleArtistStar() } label: { Image(systemName: stars.isStarred(artist) ? "star.fill" : "star").foregroundStyle(.white) }
                        Button { if let f = shown.first { m.play(f, in: shown) } } label: {
                            Image(systemName: "play.fill").foregroundStyle(.black).frame(width: 34, height: 34).background(Circle().fill(Color.white))
                        }.disabled(shown.isEmpty)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ShareLink(item: URL(string: "https://music.youtube.com/channel/\(artist.id)")!) { Label("שיתוף", systemImage: "square.and.arrow.up") }
                    Button { startStation(shown) } label: { Label("יצירת תחנה", systemImage: "dot.radiowaves.left.and.right") }.disabled(shown.isEmpty)
                    Button { toggleArtistStar() } label: { Label(stars.isStarred(artist) ? "הסרה מהמועדפים" : "הוספה למועדפים", systemImage: stars.isStarred(artist) ? "star.slash" : "star") }
                } label: { Image(systemName: "ellipsis") }
            }
        }
        .toolbarColorScheme(.dark, for: .navigationBar)
        .sheet(isPresented: $showAllTop) {
            NavigationStack {
                List { ForEach(Array(shown.enumerated()), id: \.element.id) { i, t in
                    HStack(spacing: 10) { Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 26); TrackRow(t: t, list: shown) }.listRowSeparator(.hidden)
                } }.listStyle(.plain).navigationTitle("שירים מובילים").navigationBarTitleDisplayMode(.inline)
            }.environment(\.layoutDirection, .rightToLeft)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { if let c = await AviCoverColor.color(for: heroURL) { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, al: CGFloat = 0; UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &al); tint = Color(red: r * 0.28, green: g * 0.28, blue: b * 0.28) } }
        // G57: independent loads (the old single task made top songs, similar artists and the spinner wait for the slow Piped search chain).
        // G74א: a cached page (24h) renders instantly; the loaders below refresh each slice quietly and never blank
        // a cached section on a network failure. G74ג: the play button and "שירים מובילים" run on the fallback list
        // the moment it lands (or instantly from cache) and swap to the real top songs silently when they are ready.
        // G88 (user 17:42, via main): on his phone the page stuck on the skeleton with only the fallback songs
        // showing - the releases await never completed. URLSession's data timer resets on trickled bytes, so a
        // stalled connection can hold it open indefinitely. Every load now races a clock; a timeout leaves the
        // section on its cache/empty state and the skeleton ALWAYS clears.
        .task {   // cached page first - instant re-entry
            if let c = AviAPI.cachedArtistPage(artist.id) {
                if releases.isEmpty { releases = c.releases }
                if similar.isEmpty { similar = c.similar }
                if songs.isEmpty { songs = c.songs }
                loaded = true
            }
        }
        // G95 (user 19:09, via main): on his phone only "שירים מובילים" survived. Cause: the G88 races are
        // ONE-SHOT - when a clock won, the stalled call was cancelled and its section stayed empty forever
        // (the workers are healthy; OBSERVED live test: releases for this artist answered 200 in ~1.4s).
        // Fix: releases and similar RETRY with longer budgets before giving up. loaded still clears after the
        // first attempt so the skeleton never sticks (G88's guarantee).
        .task {   // releases (worker) -> albums show at once, then top songs
            for wait: UInt64 in [12, 20, 30] {
                if let r = await Self.race(wait, { await AviAPI.releases(artist.id) }), !r.isEmpty { releases = r; AviAPI.cacheArtistPageSlice(artist.id, releases: r); break }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            loaded = true
            if let t = await Self.race(30, { await AviTopSongs.topSongs(artistId: artist.id, releases: releases) }), !t.isEmpty { top = t }
        }
        .task {
            for wait: UInt64 in [12, 25] {
                if let s = await Self.race(wait, { await AviAPI.similarArtists(artist.id) }), !s.isEmpty { similar = s; AviAPI.cacheArtistPageSlice(artist.id, similar: s); break }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .task {   // Piped search: only the fallback list for the play button
            guard let all = await Self.race(15, { await AviAPI.search(artist.name) }) else { return }
            let key = AviAPI.norm(artist.name)
            let f = all.filter { AviAPI.norm($0.artist).contains(key) && $0.dur > 60 && $0.dur < 900 }
            if !f.isEmpty { songs = f; AviAPI.cacheArtistPageSlice(artist.id, songs: f) }
        }
    }

    // G88: first finisher wins; the clock arm returns nil on a timeout. Bounded so no section can hang the page.
    private static func race<T: Sendable>(_ seconds: UInt64, _ op: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await op() }
            group.addTask { try? await Task.sleep(nanoseconds: seconds * 1_000_000_000); return nil }
            let r = await group.next() ?? nil
            group.cancelAll()
            return r
        }
    }
}

// G95: a live/concert release (the הופעות shelf). Hebrew and English markers in the title.
private func isLiveRelease(_ title: String) -> Bool {
    let t = title.lowercased()
    return t.contains("לייב") || t.contains("הופעה") || t.contains("live")
}

struct AviArtistScrollKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
