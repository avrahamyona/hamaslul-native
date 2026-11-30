import Foundation

// Same two audio servers the site uses (playback-resilience.js v225). Both are probed in parallel with a 1-byte range
// request and the first one that answers 200/206 wins. A cold song can need 5 to 10 seconds, so the timeout is 12 s.
enum AviWorkers {
    static let hosts = [
        "https://avi-music-account-staging.avi-music.workers.dev",
        "https://avi-music-audio.avi-music.workers.dev",
    ]
    static func url(_ host: String, _ id: String) -> URL? {
        URL(string: host + "/audio/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id))
    }
    static func pick(_ id: String) async -> URL? {
        await withTaskGroup(of: URL?.self) { g in
            for h in hosts {
                g.addTask {
                    guard let u = url(h, id) else { return nil }
                    var r = URLRequest(url: u, timeoutInterval: 12)
                    r.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                    guard let (_, resp) = try? await URLSession.shared.data(for: r),
                          let c = (resp as? HTTPURLResponse)?.statusCode, c == 200 || c == 206 else { return nil }
                    return u
                }
            }
            for await r in g { if let r { g.cancelAll(); return r } }
            return nil
        }
    }
}
