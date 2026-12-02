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

    // v183 port (queue-album-fixes.js): the worker and Piped race; the fastest nonempty,
    // identity-checked source wins. A 24h UserDefaults cache is the fallback when both fail
    // (the site's "עותק שמור"); the cache is never served first.
    static func album(_ id: String) async -> AviAlbumDetail? {
        guard id.count >= 10, id.count <= 100, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
        let winner: AviAlbumDetail? = await withTaskGroup(of: AviAlbumDetail?.self) { group in
            group.addTask { await albumFromWorker(id) }
            group.addTask { await albumFromPiped(id) }
            var result: AviAlbumDetail? = nil
            for await r in group { if let r { result = r; break } }
            group.cancelAll()
            return result
        }
        if let winner { cacheAlbum(winner, id: id); return winner }
        return cachedAlbum(id: id)
    }

    private static func albumDuration(_ t: [String: Any]) -> Int {
        if let d = t["dur"] as? Int, d > 0 { return d }
        if let d = t["duration"] as? Int, d > 0 { return d }
        let s = ((t["duration"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        guard s.range(of: #"^\d+(?::\d{1,2}){1,2}$"#, options: .regularExpression) != nil else { return 0 }
        return s.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
    }

    // Worker /album/<OLAK5uy id>: same identity checks as the site - response playlistId must
    // equal the request, each track must carry verifiedId == id and an 11-char video id.
    private static func albumFromWorker(_ id: String) async -> AviAlbumDetail? {
        guard id.hasPrefix("OLAK5uy_"), let j = try? await get("/album/\(id)"),
              (j["playlistId"] as? String) == id else { return nil }
        let artists = ((j["artists"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        let albumArtist = artists.first ?? ""
        let tracks: [AviTrack] = ((j["tracks"] as? [[String: Any]]) ?? []).compactMap { t in
            guard let vid = t["id"] as? String, vid.count == 11,
                  vid.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }),
                  (t["verifiedId"] as? String) == id,
                  let title = t["title"] as? String, !title.isEmpty else { return nil }
            return AviTrack(id: vid, title: title, artist: albumArtist.isEmpty ? ((t["artist"] as? String) ?? "") : albumArtist,
                            dur: albumDuration(t))
        }
        guard !tracks.isEmpty else { return nil }
        return AviAlbumDetail(title: (j["title"] as? String) ?? "", kind: (j["type"] as? String) ?? "",
                              year: (j["releaseYear"] as? String) ?? "", artists: artists, tracks: tracks)
    }

    private static func albumStreamId(_ url: String) -> String {
        guard let r = url.range(of: "v=") else { return "" }
        return String(url[r.upperBound...].prefix(11))
    }

    // Piped /playlists/<id> fallback (self-contained copy of the stream mapping; the one in
    // AviAPI.swift is file-private). Display title drops the "Album - " prefix like the site.
    private static func albumFromPiped(_ id: String) async -> AviAlbumDetail? {
        guard let j = try? await piped("/playlists/\(id)") else { return nil }
        let tracks: [AviTrack] = ((j["relatedStreams"] as? [[String: Any]]) ?? []).compactMap { it in
            guard (it["type"] as? String) == "stream", let u = it["url"] as? String else { return nil }
            let vid = albumStreamId(u)
            guard vid.count == 11 else { return nil }
            return AviTrack(id: vid, title: (it["title"] as? String) ?? "",
                            artist: ((it["uploaderName"] as? String) ?? "").replacingOccurrences(of: " - Topic", with: ""),
                            dur: max((it["duration"] as? Int) ?? 0, 0))
        }
        guard !tracks.isEmpty else { return nil }
        let uploader = (j["uploader"] as? String) ?? ""
        let name = ((j["name"] as? String) ?? "").replacingOccurrences(of: #"^Album [–-] "#, with: "", options: .regularExpression)
        return AviAlbumDetail(title: name, kind: "", year: "", artists: uploader.isEmpty ? [] : [uploader], tracks: tracks)
    }

    // G74א (user approved 8:25): the artist page caches releases + similar artists + the fallback song list
    // for 24h (same UserDefaults pattern as the album cache). A cached page renders instantly on re-entry;
    // the loaders then refresh each slice quietly and re-save it (merge - one slice never wipes another).
    private static let artistPagePrefix = "avi_artistpage_v1_"
    static func cachedArtistPage(_ id: String) -> (releases: [AviAlbumRef], similar: [AviArtist], songs: [AviTrack])? {
        guard let data = UserDefaults.standard.data(forKey: artistPagePrefix + id),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let savedAt = j["savedAt"] as? TimeInterval, Date().timeIntervalSince1970 - savedAt < 86400 else { return nil }
        let releases: [AviAlbumRef] = ((j["releases"] as? [[String: Any]]) ?? []).compactMap { r in
            guard let i = r["i"] as? String, let t = r["t"] as? String else { return nil }
            return AviAlbumRef(id: i, title: t, thumb: (r["h"] as? String).flatMap { URL(string: $0) },
                               artistName: (r["a"] as? String) ?? "", year: (r["y"] as? String) ?? "", kind: (r["k"] as? String) ?? "album")
        }
        let similar: [AviArtist] = ((j["similar"] as? [[String: Any]]) ?? []).compactMap { r in
            guard let i = r["i"] as? String, let n = r["n"] as? String else { return nil }
            return AviArtist(id: i, name: n, avatar: (r["h"] as? String).flatMap { URL(string: $0) })
        }
        let songs: [AviTrack] = ((j["songs"] as? [[String: Any]]) ?? []).compactMap { r in
            guard let i = r["i"] as? String, let t = r["t"] as? String else { return nil }
            return AviTrack(id: i, title: t, artist: (r["a"] as? String) ?? "", dur: (r["d"] as? Int) ?? 0)
        }
        guard !releases.isEmpty || !similar.isEmpty || !songs.isEmpty else { return nil }
        return (releases, similar, songs)
    }
    static func cacheArtistPageSlice(_ id: String, releases: [AviAlbumRef]? = nil, similar: [AviArtist]? = nil, songs: [AviTrack]? = nil) {
        let key = artistPagePrefix + id
        var j: [String: Any] = (UserDefaults.standard.data(forKey: key)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
        if let releases { j["releases"] = releases.map { ["i": $0.id, "t": $0.title, "h": $0.thumb?.absoluteString ?? "", "a": $0.artistName, "y": $0.year, "k": $0.kind] } }
        if let similar { j["similar"] = similar.map { ["i": $0.id, "n": $0.name, "h": $0.avatar?.absoluteString ?? ""] } }
        if let songs { j["songs"] = songs.map { ["i": $0.id, "t": $0.title, "a": $0.artist, "d": $0.dur] } }
        j["savedAt"] = Date().timeIntervalSince1970
        if let data = try? JSONSerialization.data(withJSONObject: j) { UserDefaults.standard.set(data, forKey: key) }
    }

    private static let albumCachePrefix = "avi_album_"
    private static func cacheAlbum(_ d: AviAlbumDetail, id: String) {
        let tracks = d.tracks.map { ["i": $0.id, "t": $0.title, "a": $0.artist, "d": $0.dur] as [String: Any] }
        let obj: [String: Any] = ["name": d.title, "kind": d.kind, "year": d.year, "artists": d.artists,
                                  "tracks": tracks, "savedAt": Date().timeIntervalSince1970, "playlistId": id]
        if let data = try? JSONSerialization.data(withJSONObject: obj) {
            UserDefaults.standard.set(data, forKey: albumCachePrefix + id)
        }
    }
    private static func cachedAlbum(id: String) -> AviAlbumDetail? {
        guard let data = UserDefaults.standard.data(forKey: albumCachePrefix + id),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (j["playlistId"] as? String) == id,
              let savedAt = j["savedAt"] as? TimeInterval, Date().timeIntervalSince1970 - savedAt < 86400 else { return nil }
        let tracks: [AviTrack] = ((j["tracks"] as? [[String: Any]]) ?? []).compactMap { r in
            guard let i = r["i"] as? String, let t = r["t"] as? String else { return nil }
            return AviTrack(id: i, title: t, artist: (r["a"] as? String) ?? "", dur: (r["d"] as? Int) ?? 0)
        }
        guard !tracks.isEmpty else { return nil }
        return AviAlbumDetail(title: (j["name"] as? String) ?? "", kind: (j["kind"] as? String) ?? "",
                              year: (j["year"] as? String) ?? "", artists: (j["artists"] as? [String]) ?? [], tracks: tracks)
    }
}
