import Foundation

struct AviArtist: Hashable, Identifiable {
    var id: String            // channel id (UC...)
    var name: String
    var avatar: URL?
}
struct AviAlbumRef: Hashable, Identifiable {
    var id: String            // playlist id (OLAK5uy_...)
    var title: String
    var thumb: URL?
    var artistName: String = ""
    var year: String = ""
    var kind: String = ""     // album / single / ep
}
struct AviAlbumDetail {
    var title: String
    var kind: String
    var year: String
    var artists: [String]
    var tracks: [AviTrack]
}

extension AviAPI {
    private static func chId(_ u: String) -> String {
        guard let r = u.range(of: "/channel/") else { return "" }
        return String(u[r.upperBound...].prefix(24))
    }
    private static func plId(_ u: String) -> String {
        guard let r = u.range(of: "list=") else { return "" }
        return String(u[r.upperBound...].prefix(60))
    }
    private static func url(_ s: Any?) -> URL? { (s as? String).flatMap { URL(string: $0) } }
    private static func get(_ path: String) async throws -> [String: Any] {
        guard let u = URL(string: worker.absoluteString + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: u); req.timeoutInterval = 15
        let (d, r) = try await URLSession.shared.data(for: req)
        guard (r as? HTTPURLResponse)?.statusCode == 200,
              let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw URLError(.badServerResponse) }
        return o
    }
    private static func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }

    static func searchArtists(_ q: String) async -> [AviArtist] {
        async let a = try? piped("/search?q=\(enc(q))&filter=music_artists")
        async let c = try? piped("/search?q=\(enc(q))&filter=channels")
        var out: [(AviArtist, Int)] = []; var seen = Set<String>()
        for r in [await a, await c] {
            for it in (r?["items"] as? [[String: Any]]) ?? [] {
                guard (it["type"] as? String) == "channel", let u = it["url"] as? String else { continue }
                let id = chId(u)
                guard !id.isEmpty, seen.insert(id).inserted else { continue }
                let name = (it["name"] as? String) ?? ""
                out.append((AviArtist(id: id, name: name.replacingOccurrences(of: " - Topic", with: ""), avatar: url(it["thumbnail"])),
                            (it["subscriberCount"] as? Int) ?? 0))
            }
        }
        return out.sorted { $0.1 > $1.1 }.map { $0.0 }
    }

    static func searchAlbums(_ q: String) async -> [AviAlbumRef] {
        guard let j = try? await piped("/search?q=\(enc(q))&filter=music_albums") else { return [] }
        return ((j["items"] as? [[String: Any]]) ?? []).compactMap { x in
            guard (x["type"] as? String) == "playlist", let u = x["url"] as? String else { return nil }
            let id = plId(u); guard !id.isEmpty else { return nil }
            return AviAlbumRef(id: id, title: (x["name"] as? String) ?? (x["title"] as? String) ?? "",
                               thumb: url(x["thumbnail"]), artistName: (x["uploaderName"] as? String) ?? "")
        }
    }

    // Worker /music-artist/<UC id>: releases with declared years. Newest first.
    static func releases(_ artistId: String) async -> [AviAlbumRef] {
        guard let j = try? await get("/music-artist/\(artistId)") else { return [] }
        let rows = (j["releases"] as? [[String: Any]]) ?? []
        return rows.compactMap { r in
            guard let pl = r["plId"] as? String, !pl.isEmpty else { return nil }
            return AviAlbumRef(id: pl, title: (r["title"] as? String) ?? "", thumb: url(r["thumb"]),
                               artistName: (r["artistName"] as? String) ?? "", year: (r["releaseYear"] as? String) ?? "",
                               kind: (r["releaseType"] as? String) ?? "album")
        }.sorted { $0.year > $1.year }
    }

    static func similarArtists(_ artistId: String) async -> [AviArtist] {
        guard let j = try? await get("/similar-artists/\(artistId)") else { return [] }
        return ((j["artists"] as? [[String: Any]]) ?? []).compactMap { a in
            guard let id = a["id"] as? String, let n = a["name"] as? String else { return nil }
            return AviArtist(id: id, name: n, avatar: url(a["avatar"]))
        }
    }

    // Worker /album/<OLAK5uy id>.
    static func album(_ id: String) async -> AviAlbumDetail? {
        guard let j = try? await get("/album/\(id)") else { return nil }
        func secs(_ s: String) -> Int {
            let p = s.split(separator: ":").compactMap { Int($0) }
            return p.count == 2 ? p[0] * 60 + p[1] : 0
        }
        let tracks: [AviTrack] = ((j["tracks"] as? [[String: Any]]) ?? []).compactMap { t in
            guard let vid = t["id"] as? String, let title = t["title"] as? String else { return nil }
            return AviTrack(id: vid, title: title, artist: (t["artist"] as? String) ?? "", dur: secs((t["duration"] as? String) ?? ""))
        }
        guard !tracks.isEmpty else { return nil }
        let artists = ((j["artists"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        return AviAlbumDetail(title: (j["title"] as? String) ?? "", kind: (j["type"] as? String) ?? "",
                              year: (j["releaseYear"] as? String) ?? "", artists: artists, tracks: tracks)
    }
}
