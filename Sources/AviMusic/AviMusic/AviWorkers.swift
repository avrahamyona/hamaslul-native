import Foundation

// Same two audio servers the site uses (playback-resilience.js v225). Both are probed in parallel with a 1-byte range
// request and the first one that answers 200/206 wins. A cold song can need 5 to 10 seconds, so the timeout is 12 s.
enum AviWorkers {
    static let hosts = [
        "https://avi-music-account-staging.avi-music.workers.dev",
        "https://avi-music-audio.avi-music.workers.dev",
    ]
    // G68 (user 00:29-00:30: every song suddenly slow): YouTube currently walls/throttles datacenter IPs
    // (the workers run on Cloudflare), so a worker can answer yet trickle. When worker attempts start failing
    // the model marks the window; while it lasts, loads skip the worker rungs and go straight to on-device
    // extraction (the phone's home IP is not bot-walled). Self-heals after 5 minutes.
    static private(set) var badUntil: Date?
    static var isHealthy: Bool { badUntil.map { Date() > $0 } ?? true }
    static func markBad(minutes: Double = 5) { badUntil = Date().addingTimeInterval(minutes * 60) }
    static func url(_ host: String, _ id: String) -> URL? {
        URL(string: host + "/audio/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id))
    }
    static func pick(_ id: String) async -> URL? {
        let u = await probe(id)
        if u == nil { markBad() }   // G68: both hosts failed their probe - stop paying 12 s timeouts on every song for a while
        return u
    }
    // G71b (user 08:03, "songs that never play"): one probed worker shot used only as a last resort while the
    // window is sick - slow beats silent for a cipher-only video. A failure here does NOT extend the sick window.
    static func lastResort(_ id: String) async -> URL? { await probe(id) }
    private static func probe(_ id: String) async -> URL? {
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
