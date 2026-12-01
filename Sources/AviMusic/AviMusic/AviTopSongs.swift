import Foundation

// top-songs.js v204: an artist's "top songs" are built from the artist's own releases and
// ranked by play counts - never from a free search that can mix in other artists' covers.
// Same rules as the site: non-live releases only, at most 40 releases, fetched 4 at a time,
// give up after 4 failed releases, dedupe by cleaned title keeping the most-played version,
// keep only tracks with plays, top 10, cached 12 hours per channel, and an empty result when
// fewer than 3 ranked tracks survive (the caller then keeps its existing list).
enum AviTopSongs {
    private static let ttl: TimeInterval = 12 * 3600
    private struct Entry: Codable { var at: Date; var tracks: [AviTrack] }

    /// playCountText like "12,340,567" or "4.2M" -> plays (top-songs.js plays()).
    static func plays(_ text: String?) -> Int {
        guard let text else { return 0 }
        let cleaned = text.replacingOccurrences(of: ",", with: "")
        guard let m = cleaned.range(of: #"([\d.]+)\s*([KMB])?"#, options: [.regularExpression, .caseInsensitive]) else { return 0 }
        let s = String(cleaned[m])
        let mult: Double
        var num = s
        if let last = s.last, "kmbKMB".contains(last) {
            num = String(s.dropLast())
            switch Character(last.uppercased()) { case "K": mult = 1e3; case "M": mult = 1e6; default: mult = 1e9 }
        } else { mult = 1 }
        guard let n = Double(num.trimmingCharacters(in: .whitespaces)), n.isFinite else { return 0 }
        return Int((n * mult).rounded())
    }

    /// titleKey(): lowercase, drop parenthetical/bracket parts, keep letters and digits only.
    static func titleKey(_ s: String) -> String {
        var t = s.lowercased()
        t = t.replacingOccurrences(of: #"\(.*?\)|\[.*?\]"#, with: "", options: .regularExpression)
        return String(t.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func cacheKey(_ chId: String) -> String { "avi_top_v1_" + chId }
    private static func read(_ chId: String) -> [AviTrack]? {
        guard let d = UserDefaults.standard.data(forKey: cacheKey(chId)),
              let e = try? JSONDecoder().decode(Entry.self, from: d),
              Date().timeIntervalSince(e.at) < ttl, !e.tracks.isEmpty else { return nil }
        return e.tracks
    }
    private static func write(_ chId: String, _ tracks: [AviTrack]) {
        if let d = try? JSONEncoder().encode(Entry(at: Date(), tracks: tracks)) {
            UserDefaults.standard.set(d, forKey: cacheKey(chId))
        }
    }

    /// One release's tracks with play counts, straight from the worker /album endpoint.
    /// (Fetches on its own so AviAPI2 stays untouched; same endpoint AviAPI2.album uses.)
    private static func releaseTracks(_ a: AviAlbumRef) async -> [(AviTrack, Int)]? {
        guard a.id.range(of: #"^OLAK5uy_[A-Za-z0-9_-]{10,80}$"#, options: .regularExpression) != nil else { return [] }
        let url = AviAPI.worker.appendingPathComponent("album/" + (a.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? a.id))
        var req = URLRequest(url: url); req.timeoutInterval = 8
        guard let (d, _) = try? await URLSession.shared.data(for: req),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              (j["playlistId"] as? String) == a.id,
              let rows = j["tracks"] as? [[String: Any]] else { return nil }
        return rows.compactMap { t in
            guard let vid = t["id"] as? String, vid.count == 11,
                  vid.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }),
                  (t["verifiedId"] as? String) == a.id,
                  let title = t["title"] as? String, !title.isEmpty else { return nil }
            return (AviTrack(id: vid, title: title, artist: (t["artist"] as? String) ?? a.artistName, dur: 0), plays(t["playCountText"] as? String))
        }
    }

    static func topSongs(artistId chId: String, releases: [AviAlbumRef]) async -> [AviTrack] {
        if let cached = read(chId) { return cached }
        let rels = Array(releases.filter { $0.kind != "live" && $0.id.hasPrefix("OLAK5uy_") }.prefix(16))   // G57: was 40 (10 sequential batches at up to 12 s each on a cold worker)
        var all: [(AviTrack, Int)] = []
        var failed = 0
        var i = 0
        while i < rels.count, failed < 4 {   // the site's 4 parallel workers, batch by batch
            let batch = Array(rels[i..<min(i + 4, rels.count)]); i += batch.count
            let results = await withTaskGroup(of: [(AviTrack, Int)]?.self) { g in
                for a in batch { g.addTask { await releaseTracks(a) } }
                var out: [[(AviTrack, Int)]?] = []
                for await r in g { out.append(r) }
                return out
            }
            for r in results { if let r { all.append(contentsOf: r) } else { failed += 1 } }
        }
        var best: [String: (AviTrack, Int)] = [:]
        for (t, p) in all {
            let k = titleKey(t.title).isEmpty ? t.id : titleKey(t.title)
            if best[k] == nil || p > best[k]!.1 { best[k] = (t, p) }
        }
        let ranked = best.values.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(10).map { $0.0 }
        guard ranked.count >= 3 else { return [] }
        if failed < 4 { write(chId, Array(ranked)) }
        return Array(ranked)
    }
}
