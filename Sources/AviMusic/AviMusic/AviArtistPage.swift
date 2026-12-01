import SwiftUI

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

    var body: some View {
        let shown = top.isEmpty ? songs : top
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                AviScrollProbe()
                ZStack(alignment: .bottom) {
                    AsyncImage(url: artist.avatar.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "=s176", with: "=s800")) }) { ph in
                        switch ph { case .success(let i): i.resizable().aspectRatio(contentMode: .fill); default: Color(.secondarySystemFill) }
                    }.frame(maxWidth: .infinity).frame(height: 420).clipped()
                    LinearGradient(colors: [.clear, Color(.systemBackground)], startPoint: .init(x: 0.5, y: 0.5), endPoint: .bottom)
                    VStack(spacing: 14) {
                        Text(artist.name).font(.system(size: 34, weight: .bold)).multilineTextAlignment(.center).lineLimit(2)
                        HStack(spacing: 28) {
                            AviStarButton(on: stars.isStarred(artist)) { stars.toggle(artist) }
                                .frame(width: 48, height: 48).background(Circle().fill(Color(.secondarySystemFill)))
                            Button { if let f = shown.first { m.play(f, in: shown) } } label: {
                                Image(systemName: "play.fill").font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                                    .frame(width: 66, height: 66).background(Circle().fill(scheme == .dark ? Color.white : aviRed))
                            }.buttonStyle(.plain).disabled(shown.isEmpty)
                            ShareLink(item: URL(string: "https://music.youtube.com/channel/\(artist.id)")!) {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold))
                                    .frame(width: 48, height: 48).background(Circle().fill(Color(.secondarySystemFill)))
                            }.buttonStyle(.plain)
                        }.foregroundStyle(.primary)
                    }.padding(.bottom, 6)
                }.frame(height: 420)

                if !loaded { ProgressView().frame(maxWidth: .infinity) }

                if let l = latest {
                    NavigationLink(value: l) {
                        HStack(spacing: 12) {
                            Button { stars.toggle(l) } label: {
                                Image(systemName: stars.isStarred(l) ? "checkmark" : "plus").font(.system(size: 16, weight: .bold))
                                    .frame(width: 36, height: 36).background(Circle().fill(Color(.secondarySystemFill)))
                            }.buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("יצא לאחרונה" + (l.year.isEmpty ? "" : " · \(l.year)")).font(.system(size: 12)).foregroundStyle(.secondary)
                                Text(l.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                Text(l.kind.isEmpty ? "אלבום" : (l.kind == "album" ? "אלבום" : "סינגל"))
                                    .font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Cover(url: l.thumb, size: 72)
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
                        .padding(.horizontal, 20).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }

                if !shown.isEmpty {
                    Button { showAllTop = true } label: { HStack(spacing: 4) { Text("שירים מובילים").font(.system(size: 22, weight: .bold)); Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary); Spacer() }.contentShape(Rectangle()) }.buttonStyle(.plain).padding(.horizontal, 20)
                    ForEach(shown.prefix(5)) { t in TrackRow(t: t, list: shown).padding(.horizontal, 20) }
                }
                Spacer().frame(height: 18)
                ReleaseShelf(title: "אלבומים", items: releases.filter { $0.kind == "album" })
                ReleaseShelf(title: "סינגלים ו-EP", items: releases.filter { $0.kind != "album" })
                if !similar.isEmpty {
                    HStack(spacing: 4) { Text("אולי יעניין אותך").font(.system(size: 22, weight: .bold)); Spacer() }.padding(.horizontal, 20)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(similar) { a in
                                NavigationLink(value: a) {
                                    VStack(spacing: 6) { Cover(url: a.avatar, size: 110, round: true)    // round photo = artist page
                                        Text(a.name).font(.system(size: 13)).lineLimit(1).frame(width: 110) }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 20)
                    }
                }
            }.padding(.bottom, 190)
        }
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: $showAllTop) {
            NavigationStack {
                List { ForEach(Array(shown.enumerated()), id: \.element.id) { i, t in
                    HStack(spacing: 10) { Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 26); TrackRow(t: t, list: shown) }.listRowSeparator(.hidden)
                } }.listStyle(.plain).navigationTitle("שירים מובילים").navigationBarTitleDisplayMode(.inline)
            }.environment(\.layoutDirection, .rightToLeft)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            async let s = AviAPI.search(artist.name)
            async let r = AviAPI.releases(artist.id)
            async let sim = AviAPI.similarArtists(artist.id)
            let all = await s
            let key = AviAPI.norm(artist.name)
            songs = all.filter { AviAPI.norm($0.artist).contains(key) && $0.dur > 60 && $0.dur < 900 }
            releases = await r
            top = await AviTopSongs.topSongs(artistId: artist.id, releases: releases)
            similar = await sim
            loaded = true
        }
    }
}
