import Foundation

struct AviTrack: Codable, Identifiable, Equatable, Hashable {
    var id: String          // YouTube video id
    var title: String
    var artist: String
    var dur: Int = 0
    var thumb: URL { URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")! }
}

// Same backends as the site (app.js): Piped public hosts for search/related, the Avi Music worker for ad-free audio.
enum AviAPI {
    static let worker = URL(string: "https://avi-music-audio.avi-music.workers.dev")!
    static let hosts = [
        "https://api.piped.private.coffee", "https://pipedapi.kavin.rocks",
        "https://pipedapi.adminforge.de", "https://pipedapi.reallyaweso.me", "https://pipedapi.leptons.xyz",
    ]
    static func audioURL(_ id: String) -> URL { worker.appendingPathComponent("audio/\(id)") }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 8
        return URLSession(configuration: c)
    }()
    private static var preferred: String?

    // Tries hosts one after the other (preferred first), like pipedFetch in the site.
    static func piped(_ path: String) async throws -> [String: Any] {
        var order = hosts
        if let p = preferred, let i = order.firstIndex(of: p) { order.remove(at: i); order.insert(p, at: 0) }
        var last: Error = URLError(.cannotFindHost)
        for h in order {
            guard let url = URL(string: h + path) else { continue }
            do {
                let (data, resp) = try await session.data(from: url)
                guard (resp as? HTTPURLResponse)?.statusCode == 200,
                      let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.badServerResponse) }
                preferred = h
                return obj
            } catch { last = error }
        }
        throw last
    }

    private static func vid(_ url: String) -> String {
        guard let r = url.range(of: "v=") else { return "" }
        return String(url[r.upperBound...].prefix(11))
    }
    private static func map(_ item: [String: Any]) -> AviTrack? {
        guard (item["type"] as? String) == "stream", let u = item["url"] as? String else { return nil }
        let id = vid(u)
        guard id.count == 11 else { return nil }
        let dur = (item["duration"] as? Int) ?? 0
        return AviTrack(id: id, title: (item["title"] as? String) ?? "",
                        artist: ((item["uploaderName"] as? String) ?? "").replacingOccurrences(of: " - Topic", with: ""),
                        dur: max(dur, 0))
    }

    static func norm(_ s: String) -> String {
        let cleaned = s.lowercased().unicodeScalars.filter { !(0x0591...0x05C7).contains($0.value) }
        let str = String(String.UnicodeScalarView(cleaned))
        return str.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
    // Port of scoreTrack from the site.
    static func score(_ t: AviTrack, _ q: String) -> Int {
        let nq = norm(q); if nq.isEmpty { return 0 }
        let nt = norm(t.title), na = norm(t.artist)
        var s = 0
        if nt == nq { s += 120 } else if nt.contains(nq) { s += 80 }
        else if let f = nq.split(separator: " ").first, nt.hasPrefix(String(f)) { s += 5 }
        let words = nq.split(separator: " ").map(String.init).filter { $0.count > 1 }
        var hits = 0
        for w in words { if nt.contains(w) { hits += 1; s += 12 } else if na.contains(w) { s += 4 } }
        if !words.isEmpty && hits == words.count { s += 40 }
        if !na.isEmpty && nq.contains(na) { s += 15 }
        return s
    }

    static func search(_ q: String) async -> [AviTrack] {
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        async let songs = try? piped("/search?q=\(enc)&filter=music_songs")
        async let vids = try? piped("/search?q=\(enc)&filter=videos")
        var out: [AviTrack] = []
        var seen = Set<String>()
        for r in [await songs, await vids] {
            for it in (r?["items"] as? [[String: Any]]) ?? [] {
                if let t = map(it), seen.insert(t.id).inserted { out.append(t) }
            }
        }
        // stable relevance sort, then v226 name-match ranking (AviSearchRank.swift)
        let sorted = out.enumerated().sorted { a, b in
            let sa = score(a.element, q), sb = score(b.element, q)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map { $0.element }
        return rankResults(sorted, q)
    }

    // Similar songs for autoplay (relatedStreams of the seed), different titles only.
    static func related(to seed: AviTrack) async -> [AviTrack] {
        guard let j = try? await piped("/streams/\(seed.id)") else { return [] }
        let seedTitle = norm(seed.title)
        var seen = Set([seed.id]); var out: [AviTrack] = []
        for it in (j["relatedStreams"] as? [[String: Any]]) ?? [] {
            guard let t = map(it), t.dur > 60, t.dur < 600, seen.insert(t.id).inserted else { continue }
            if norm(t.title) == seedTitle { continue }
            out.append(t)
        }
        return Array(uniqueSongs(out).prefix(25))
    }
}
