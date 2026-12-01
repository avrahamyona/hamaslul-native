import Foundation

// Port of the site's background-queue.js: while a song plays, prepare the sources of the
// next tracks so starting them does not wait on the network. Pure preparation - it never
// changes what plays, never picks a different song, and every load() path still falls back
// to fetching fresh when the cache misses. Like the site's preparedAudio, entries live
// 4 minutes and a failed load drops its entry (preparedAudio.delete on error).

@MainActor
enum AviPreload {
    private static let validity: TimeInterval = 240   // background-queue.js: urls are valid for a few minutes, prepare 2 ahead
    private static var entries: [String: (at: Date, worker: URL)] = [:]
    private static var inflight = Set<String>()

    /// Warm the audio source for a track id. Safe to call repeatedly; at most one fetch per
    /// id per validity window. Warms the worker path only (the primary native path, matching
    /// the site's resolveAudioUrl); on-device extraction stays a fresh fallback so preload
    /// does not double Innertube traffic.
    static func prepare(_ id: String) {
        guard AviWorkers.isHealthy, !id.isEmpty, !inflight.contains(id) else { return }   // G68: no warming through a sick worker
        if let e = entries[id], Date().timeIntervalSince(e.at) < validity { return }
        inflight.insert(id)
        Task {
            let w = await AviWorkers.pick(id)
            if let w { entries[id] = (Date(), w) }
            inflight.remove(id)
            let now = Date()
            entries = entries.filter { now.timeIntervalSince($0.value.at) < validity }
        }
    }

    /// A warmed worker URL for this id, if still fresh.
    static func cachedWorker(_ id: String) -> URL? {
        guard let e = entries[id], Date().timeIntervalSince(e.at) < validity else { return nil }
        return e.worker
    }

    /// Drop one id: a failed load must never retry with the source that just failed.
    static func drop(_ id: String) { entries.removeValue(forKey: id) }
}
