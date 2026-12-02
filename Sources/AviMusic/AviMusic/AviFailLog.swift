import Foundation

// G71c (user 08:03): silent playback-failure log. The UI stays silent (G65); this keeps a small JSON of the
// last failures - which video id failed and at which stage - so a reported "this song never plays" can be
// diagnosed by class instead of by guesswork. Local only: never uploaded, no UI. The file can be read back
// from the app's Application Support directory when a report needs it.
enum AviFailLog {
    struct Entry: Codable {
        var ts: Date
        var id: String          // the recording that failed (alt-recording swaps log the failed id, not the replacement)
        var title: String
        var artist: String
        var stage: String       // "alt-recording" (this recording failed, trying another one) | "stopped" (gave up, silent stop)
        var retries: Int
        var altAttempts: Int
        var viaWorker: Bool
        var workersHealthy: Bool
    }
    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("avi-faillog.json")
    }
    static func record(_ t: AviTrack, stage: String, retries: Int, altAttempts: Int, viaWorker: Bool, workersHealthy: Bool) {
        guard let fileURL else { return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        var list = (try? Data(contentsOf: fileURL)).flatMap { try? dec.decode([Entry].self, from: $0) } ?? []
        list.append(Entry(ts: Date(), id: t.id, title: t.title, artist: t.artist, stage: stage,
                          retries: retries, altAttempts: altAttempts, viaWorker: viaWorker, workersHealthy: workersHealthy))
        if list.count > 100 { list.removeFirst(list.count - 100) }
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(list) { try? d.write(to: fileURL, options: .atomic) }
    }
}
