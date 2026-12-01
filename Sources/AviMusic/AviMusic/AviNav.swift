import SwiftUI

// "Go to artist" / "go to album" from a song row. Destinations are resolved from real catalogue data, never a title guess:
//  - artist: the top artist search hit is used only if its normalized name equals the song's artist name.
//  - album: candidate albums are searched, each is loaded, and one is used only if its track list contains this exact video id.
// If nothing verifies, the user sees "לא נמצא יעד מדויק" instead of a wrong page.
enum AviDest: Identifiable {
    case artist(AviArtist), album(AviAlbumRef)
    var id: String {
        switch self { case .artist(let a): return "ar" + a.id; case .album(let a): return "al" + a.id }
    }
}

enum AviNav {
    static func artist(for t: AviTrack) async -> AviArtist? {
        let want = AviAPI.norm(t.artist)
        guard !want.isEmpty else { return nil }
        return await AviAPI.searchArtists(t.artist).prefix(5).first { AviAPI.norm($0.name) == want }
    }
    static func album(for t: AviTrack) async -> AviAlbumRef? {
        let cands = Array(await AviAPI.searchAlbums("\(t.artist) \(t.title)").prefix(4))
        if let hit = await memberAlbum(cands, id: t.id) { return hit }
        // song-albums.js: when the title search cannot surface the album, walk the artist's
        // own releases (non-live, "חלק" volumes last, newest first), up to 16 candidates in
        // batches of 4, and keep only exact playlist membership - never title similarity.
        guard let artist = await artist(for: t) else { return nil }
        let rels = await AviAPI.releases(artist.id)
            .filter { $0.kind != "live" && $0.id.hasPrefix("OLAK5uy_") }
            .sorted { a, b in
                let pa = a.title.contains("חלק"), pb = b.title.contains("חלק")
                return pa != pb ? !pa : a.year > b.year
            }
            .prefix(16)
        var start = rels.startIndex
        while start < rels.endIndex {
            let batch = Array(rels[start..<min(start + 4, rels.endIndex)])
            start += batch.count
            if let hit = await memberAlbum(batch, id: t.id) { return hit }
        }
        return nil
    }
    // Exact membership only: the album whose track list contains this video id.
    private static func memberAlbum(_ cands: [AviAlbumRef], id: String) async -> AviAlbumRef? {
        await withTaskGroup(of: AviAlbumRef?.self) { g in
            for c in cands {
                g.addTask {
                    guard let d = await AviAPI.album(c.id), d.tracks.contains(where: { $0.id == id }) else { return nil }
                    return c
                }
            }
            for await r in g { if let r { g.cancelAll(); return r } }
            return nil
        }
    }
}

struct AviDestSheet: View {
    let d: AviDest
    var body: some View {
        NavigationStack {
            switch d {
            case .artist(let a): ArtistView(artist: a)
            case .album(let r): AlbumView(ref: r)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// Small confirmation pill like Apple Music's "נוסף לתור".
struct AviToast: View {
    @EnvironmentObject var m: AviModel
    var body: some View {
        if let t = m.toast {
            Text(t).font(.footnote.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
