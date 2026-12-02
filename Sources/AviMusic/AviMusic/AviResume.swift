import Foundation

// Port of the site's cold-start resume (app.js captureResume + the loadTrack resume check):
// while a song plays, the queue and position are saved every few seconds. On the next launch
// the same point waits paused - the site's "הקש ניגון כדי להמשיך" - and the user taps play to
// continue. Launch NEVER starts playback by itself.
// Same limits as the site: nothing is saved in the first 3 seconds of a song, and a saved
// point beyond the track's length is ignored.

struct AviResumePoint: Codable {
    var queue: [AviTrack]
    var index: Int
    var position: Double
    var playing: Bool
}

@MainActor
extension AviModel {
    static var resumeURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("avi-resume.json")
    }
    private static var lastSave = Date.distantPast

    /// captureResume(): called from the 0.5 s time observer; writes at most once every 5 s,
    /// only while actually playing, only after the first 3 seconds (same as the site).
    func captureResume() {
        guard isPlaying, position >= 3, current != nil else { return }
        let now = Date()
        guard now.timeIntervalSince(Self.lastSave) >= 5 else { return }
        Self.lastSave = now
        let p = AviResumePoint(queue: queue, index: index, position: position, playing: isPlaying)
        if let d = try? JSONEncoder().encode(p) { try? d.write(to: Self.resumeURL, options: .atomic) }
    }

    /// G70 (user 07:52: current song and the queue after it must survive leaving the app): forced save on every
    /// exit to background, even while paused - the 5 s observer only writes while playing, so a pause-then-exit
    /// used to lose the point. Same write format; restore still comes back paused, tap to continue.
    func captureResumeNow() {
        guard current != nil, position >= 3 else { return }
        let p = AviResumePoint(queue: queue, index: index, position: position, playing: isPlaying)
        if let d = try? JSONEncoder().encode(p) { try? d.write(to: Self.resumeURL, options: .atomic) }
        Self.lastSave = Date()
    }

    /// Cold start: bring back the saved queue paused at the saved position. Tap to continue.
    /// Guards mirror the site: saved position must be inside the track's length.
    /// G70: tracks with an unknown duration (dur == 0, common for fresh search results) no longer fail the check -
    /// that silently cancelled the whole restore.
    func restoreResumeIfNeeded() {
        guard queue.isEmpty, !isPlaying,
              let d = try? Data(contentsOf: Self.resumeURL),
              let p = try? JSONDecoder().decode(AviResumePoint.self, from: d),
              !p.queue.isEmpty, p.queue.indices.contains(p.index),
              p.position >= 3, p.queue[p.index].dur <= 0 || p.position < Double(p.queue[p.index].dur) else { return }
        queue = p.queue
        index = p.index
        pauseAfterLoad = p.position
        position = p.position
        resumedFromColdStart = true   // G97: the home shows an explicit "continue" banner - the mini's play button also resumes (toggle re-asserts the session, G99)
        load(p.queue[p.index])
    }
}
