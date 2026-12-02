import SwiftUI
import AVFoundation
import MediaPlayer

struct AviPlaylist: Codable, Identifiable, Equatable {
    var id: Int
    var name: String
    var tracks: [AviTrack] = []
    var createdAt: Date? = nil     // set once at creation; nil on playlists that predate G28
    var updatedAt: Date? = nil     // bumped on add/remove/reorder of its songs
    var lastPlayedAt: Date? = nil  // bumped when play/shuffle is tapped on the playlist screen
}

struct AviLibrary: Codable, Equatable {
    var liked: [AviTrack] = []
    var history: [AviTrack] = []
    var playlists: [AviPlaylist] = []

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        liked = try c.decodeIfPresent([AviTrack].self, forKey: .liked) ?? []
        history = try c.decodeIfPresent([AviTrack].self, forKey: .history) ?? []
        playlists = try c.decodeIfPresent([AviPlaylist].self, forKey: .playlists) ?? []
    }
    enum K: String, CodingKey { case liked, history, playlists }
}

/// Who owns the audio session and the lock-screen controls: songs or podcast episodes.
enum AviAudio {
    enum Owner { case music, podcast }
    @MainActor static var owner: Owner = .music
}
extension Notification.Name {
    static let aviMusicStarted = Notification.Name("aviMusicStarted")
    static let aviOpenSearch = Notification.Name("aviOpenSearch")   // G63: "הוספת שירים לתור" asks the root for the search tab
    static let aviFocusSearchField = Notification.Name("aviFocusSearchField")   // G77: a second tap on the search tab focuses the field
    static let aviOpenDest = Notification.Name("aviOpenDest")   // G94: close the full player, THEN open the artist/album page (no window-in-window)
    static let aviPodStarted = Notification.Name("aviPodStarted")
}

@MainActor
final class AviModel: ObservableObject {
    @Published var lib = AviLibrary() { didSet { save() } }
    @Published var queue: [AviTrack] = []
    @Published var shuffleOn = false
    @Published var repeatMode: AviRepeat = .off
    // G63: the queue pills. autoplayOn gates the G64 refill (off = no auto-added songs, section hidden);
    // autoMixOn (user 00:18) crossfades into the next song. Both persist on this device.
    @Published var autoplayOn = UserDefaults.standard.object(forKey: "aviAutoplayOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplayOn, forKey: "aviAutoplayOn") }
    }
    @Published var autoMixOn = UserDefaults.standard.bool(forKey: "aviAutoMixOn") {
        didSet { UserDefaults.standard.set(autoMixOn, forKey: "aviAutoMixOn"); if !autoMixOn { cancelMix() } }
    }
    private var autoplayIDs: Set<String> = []   // ids appended by the G64 refill - the queue view splits them into the "הפעלה אוטומטית" section
    func isAutoplay(_ t: AviTrack) -> Bool { autoplayIDs.contains(t.id) }
    private func pruneAutoplayIDs() {
        let ids = Set(queue.map { $0.id })
        autoplayIDs = autoplayIDs.intersection(ids)
    }
    /// The ∞ pill. Turning autoplay off drops the auto-added upcoming songs (Apple removes the section); on refills when the queue runs low.
    func setAutoplay(_ on: Bool) {
        autoplayOn = on
        if !on {
            queue = queue.enumerated().filter { $0.offset <= index || !autoplayIDs.contains($0.element.id) }.map { $0.element }
            autoplayIDs = []
        } else {
            ensureUpcoming()
        }
    }
    @Published var index = 0
    @Published var isPlaying = false
    @Published var loading = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var message: String?
    @Published var toast: String?
    func flash(_ s: String) {
        toast = s
        Task { try? await Task.sleep(nanoseconds: 1_800_000_000); if self.toast == s { self.toast = nil } }
    }

    private var player = AVPlayer()   // G63: var, not let - AutoMix swaps in the second (fading-in) player at the crossfade point
    private var timeObs: Any?
    private var endObs: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var retries = 0
    var pauseAfterLoad: Double?   // cold-start resume: AviResume.swift arms this before load(); internal (not private) so the extension can set it
    @Published var resumedFromColdStart = false   // G97 (user 19:10, via main): a restored session waits for an explicit "continue" - the home banner clears this
    private var altList: [AviTrack]?   // source-health.js: nil = not searched yet, [] = searched/in flight, non-empty = alternates to try
    private var altAttempts = 0
    private var resumeAt: Double?     // G51: same song, same position after a mid-song break
    private var midRecoveries = 0
    private var itemObs: [NSObjectProtocol] = []   // per-item stall/failure observers; removed on every load
    private var preloadedItem: (id: String, item: AVPlayerItem)?   // GF1: next song's item, resolved in the last 25 s
    private var preloadedViaWorker = false   // G68: a worker-resolved preloaded item is dropped when the worker window goes bad
    private var currentViaWorker = false     // G68: set per load attempt; a failure marks the worker window bad
    private var nextLoader: YTLoader?              // keeps a pre-resolved YT stream's loader alive
    private var preloadTask: Task<Void, Never>?

    var current: AviTrack? { queue.indices.contains(index) ? queue[index] : nil }

    private var libURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("avi-library.json")
    }
    init() {
        if let d = try? Data(contentsOf: libURL), let v = try? JSONDecoder().decode(AviLibrary.self, from: d) { lib = v }
        configureSession()
        configureRemote()
        NotificationCenter.default.addObserver(forName: .aviPodStarted, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.toggle() } }
        }
        // G99c (user 19:12/19:19, via main; mid-session silence): iOS pauses the player BEHIND the app's back -
        // a call/Siri/alarm interruption or headphones unplugged - and nothing here knew. isPlaying kept saying
        // true, so the next tap ran the PAUSE branch (literally nothing happened) and the tap after that played
        // into a deactivated session. These observers keep the flag honest. No auto-resume: the next play tap
        // re-asserts the session (configureSession in toggle, G99) and reloads a dead item (G99b).
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor in
                guard let self, AviAudio.owner == .music else { return }
                guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: raw) == .began, self.isPlaying else { return }
                self.player.pause(); self.isPlaying = false; self.updateNowPlayingTime()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor in
                guard let self, AviAudio.owner == .music else { return }
                guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable, self.isPlaying else { return }
                self.player.pause(); self.isPlaying = false; self.updateNowPlayingTime()
            }
        }
        installTimeObserver()
        restoreResumeIfNeeded()   // app.js: cold-start resume - the saved point waits paused, tap to continue
    }

    private func installTimeObserver() {
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.position = t.seconds.isFinite ? t.seconds : 0
                if self.isPlaying && !self.loading { AviStats.shared.tickSong(position: self.position, track: self.current) }
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 { self.duration = d }
                // GF1: the last 25 s of a song resolve the next queue track's source and item,
                // so the change at the end starts at once instead of a fresh network wait.
                // Preparation only - never changes what plays. Skipped in shuffle (the pick is random).
                if self.isPlaying, !self.loading, !self.shuffleOn, self.duration > 40,
                   self.position >= self.duration - 25, self.preloadedItem == nil, self.preloadTask == nil,
                   self.queue.indices.contains(self.index + 1),
                   AviWorkers.isHealthy, (self.player.currentItem?.isPlaybackLikelyToKeepUp) != false {   // G68: no resolving through a sick worker / while the current song starves
                    self.prebufferNext(self.queue[self.index + 1])
                }
                if self.autoMixOn { self.maybeAutoMix() }   // G63: crossfade starts in the last seconds, when the next item is already resolved (GF1)
                self.updateNowPlayingTime()
                self.captureResume()   // app.js captureResume: throttled internally to one write per 5 s
            }
        }
    }
    private func save() {
        if let d = try? JSONEncoder().encode(lib) { try? d.write(to: libURL, options: .atomic) }
    }

    // MARK: Library
    func isLiked(_ t: AviTrack) -> Bool { lib.liked.contains { $0.id == t.id } }
    func toggleLike(_ t: AviTrack) {
        if let i = lib.liked.firstIndex(where: { $0.id == t.id }) { lib.liked.remove(at: i) } else { lib.liked.insert(t, at: 0) }
    }

    // MARK: Playlists
    @discardableResult
    func createPlaylist(_ name: String) -> Int {
        let id = Int(Date().timeIntervalSince1970 * 1000)
        lib.playlists.append(AviPlaylist(id: id, name: name, createdAt: Date(), updatedAt: Date()))
        return id
    }
    func add(_ t: AviTrack, toPlaylist id: Int) {
        guard let i = lib.playlists.firstIndex(where: { $0.id == id }),
              !lib.playlists[i].tracks.contains(where: { $0.id == t.id }) else { return }
        lib.playlists[i].tracks.append(t)
        lib.playlists[i].updatedAt = Date()
    }
    func deletePlaylist(_ id: Int) { lib.playlists.removeAll { $0.id == id } }
    func remove(_ t: AviTrack, fromPlaylist id: Int) {
        guard let i = lib.playlists.firstIndex(where: { $0.id == id }) else { return }
        lib.playlists[i].tracks.removeAll { $0.id == t.id }
        lib.playlists[i].updatedAt = Date()
    }

    /// Playlist screen play/shuffle taps mark the playlist as played (ref #43 "תאריך הפעלה אחרון").
    func markPlaylistPlayed(_ id: Int) {
        guard let i = lib.playlists.firstIndex(where: { $0.id == id }) else { return }
        lib.playlists[i].lastPlayedAt = Date()
    }

    func moveInPlaylist(_ id: Int, from: IndexSet, to: Int) {
        guard let i = lib.playlists.firstIndex(where: { $0.id == id }) else { return }
        lib.playlists[i].tracks.move(fromOffsets: from, toOffset: to)
        lib.playlists[i].updatedAt = Date()   // G28: reorder bumps updatedAt (folded per writer's merge note)
    }

    // MARK: Station (radio): a seed song, then similar songs only.
    func station(from t: AviTrack) { play(t) }

    // MARK: Sleep timer
    @Published var sleepAt: Date?
    private var sleepTask: Task<Void, Never>?
    func setSleep(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes else { sleepAt = nil; return }
        sleepAt = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.isPlaying { self.toggle() }
            self.sleepAt = nil
        }
    }

    // MARK: Playback
    // Tapping a song plays it; G64 (user 00:04) keeps ~10 similar songs ahead via ensureUpcoming.
    func play(_ t: AviTrack, in list: [AviTrack]? = nil) {
        if let list, list.count > 1, let i = list.firstIndex(of: t) {
            queue = list; index = i
        } else {
            queue = [t]; index = 0
        }
        autoplayIDs = []   // G63: a new context has no auto-added songs yet
        start()
    }

    // G64 (user 00:04): the queue always shows ~10 songs ahead. When the last queued song starts
    // (one song of slack for the fetch), 10 more are appended in the style of the song that is
    // PLAYING - not necessarily the same artist (AviAutoplay rotates artists, dedupes titles).
    // In an album the seed is the album song that is playing, so the refill matches the album's style.
    // Hearts/stars feed the ranking through AviTaste.rank (unchanged, G48).
    private var refillInFlight = false
    private func ensureUpcoming() {
        let ahead = queue.count - 1 - index
        guard autoplayOn, ahead <= 1, !refillInFlight, let seed = current else { return }   // G63: the ∞ pill gates refills
        refillInFlight = true
        Task { [weak self] in
            let rel = await AviAPI.related(to: seed)
            guard let self else { return }
            self.refillInFlight = false
            // the user may have started a different context while we fetched
            guard self.queue.contains(where: { $0.id == seed.id }) else { return }
            let batch = AviAPI.balancedAutoplay(AviTaste.rank(rel, liked: self.lib.liked), seed: seed, existing: self.queue, limit: 10)
            self.queue.append(contentsOf: batch)
            self.autoplayIDs.formUnion(batch.map { $0.id })   // G63: these render under "הפעלה אוטומטית"
            // an empty batch (network down) is not retried here; the next start() calls this again
        }
    }
    func playNext(_ t: AviTrack) {
        if queue.isEmpty { play(t) } else { queue.insert(t, at: min(index + 1, queue.count)); flash("נוסף לתחילת התור") }
    }
    func addToEnd(_ t: AviTrack) {
        if queue.isEmpty { play(t) } else { queue.append(t); flash("נוסף לסוף התור") }
    }
    func toggleShuffle() {
        shuffleOn.toggle()
        flash(shuffleOn ? "נגינה אקראית" : "נגינה לפי הסדר")
    }
    func cycleRepeat() {
        repeatMode = repeatMode == .off ? .all : repeatMode == .all ? .one : .off
        flash(repeatMode == .off ? "בלי חזרה" : repeatMode == .all ? "חזרה על הרשימה" : "חזרה על השיר")
    }
    /// Reorder the queue without interrupting the song that is playing. The playing OCCURRENCE is tracked by position,
    /// never re-found by video id, so duplicates of the same song cannot move the playhead to the wrong copy.
    func moveQueue(from: IndexSet, to: Int) {
        var order = Array(queue.indices)
        order.move(fromOffsets: from, toOffset: to)
        guard let newIndex = order.firstIndex(of: index) else { return }
        let old = queue
        queue = order.map { old[$0] }
        index = newIndex
        pruneAutoplayIDs()   // G63
    }
    /// Remove songs by position. The playing occurrence is never removed; the index shifts by the number of removed rows before it.
    func removeFromQueue(at offsets: IndexSet) {
        let safe = IndexSet(offsets.filter { queue.indices.contains($0) && $0 != index })
        guard !safe.isEmpty else { return }
        let before = safe.filter { $0 < index }.count
        queue.remove(atOffsets: safe)
        index -= before
        pruneAutoplayIDs()   // G63
    }

    /// Clear the queue around the song that is playing. The current track is never removed
    /// mid-play; with nothing queued beyond it there is nothing to clear.
    func clearQueue() {
        guard queue.indices.contains(index), queue.count > 1 else { return }
        queue = [queue[index]]
        index = 0
        autoplayIDs = []   // G63
        flash("התור נוקה")
    }
    func jump(to i: Int) { guard queue.indices.contains(i) else { return }; index = i; start() }

    // background-queue.js: while this song starts, warm the sources of the next two queue
    // tracks. Preparation only - it never changes what plays. Requires AviPreload.swift.
    private func prepareUpcoming() {
        guard queue.indices.contains(index + 1) else { return }
        for t in queue[(index + 1)...].prefix(3) { AviPreload.prepare(t.id) }   // direct-speed.js prewarmUpcomingDirect warms up to 3 upcoming
    }
    // GF1: resolve the next track's source and build its item ahead of time, so the end-of-song
    // change does not wait on worker probing / extraction. Preparation only; load() still falls
    // back to a fresh resolve whenever the pre-resolved item is missing or for another track.
    private func prebufferNext(_ t: AviTrack) {
        preloadTask = Task { [weak self] in
            guard let self else { return }
            self.preloadedViaWorker = false   // G68: reset per resolution round
            var asset: AVURLAsset?
            var w = AviPreload.cachedWorker(t.id)
            if w == nil { w = await AviWorkers.pick(t.id) }
            if let w { asset = AVURLAsset(url: w); self.preloadedViaWorker = true }
            if asset == nil, let f = await YTExtract.resolve(t.id) {
                let l = YTLoader(f)
                self.nextLoader = l
                let a = AVURLAsset(url: URL(string: "avitube://stream.mp4")!)
                a.resourceLoader.setDelegate(l, queue: DispatchQueue(label: "avi.loader.next"))
                asset = a
            }
            guard !Task.isCancelled, let asset else { self.preloadTask = nil; return }
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 45   // hold a real buffer once it starts, not only headers
            self.preloadedItem = (t.id, item)
            self.preloadTask = nil
        }
    }

    private func start() {
        guard let t = current else { return }
        configureSession()   // G99: re-assert .playback on EVERY play - the G90 voice search (or any future path) can hijack the session and kill playback silently
        resumedFromColdStart = false   // G97: a real play ends the restored state
        cancelMix()   // G63: any new song cancels a crossfade in flight
        retries = 0
        midRecoveries = 0
        resumeAt = nil
        altList = nil
        altAttempts = 0
        message = nil
        AviAudio.owner = .music
        NotificationCenter.default.post(name: .aviMusicStarted, object: nil)
        loading = true; position = 0; duration = Double(t.dur)
        lib.history.removeAll { $0.id == t.id }
        lib.history.insert(t, at: 0)
        if lib.history.count > 200 { lib.history.removeLast(lib.history.count - 200) }
        load(t)
        prepareUpcoming()
        updateNowPlaying(t)   // G68: ensureUpcoming moved to readyToPlay - the related-songs fetch no longer competes with the song's first bytes
    }
    private var loader: YTLoader?
    // attempt 0: on-device extraction (the phone's own IP is not bot-blocked); 1: worker; 2: device again; 3: worker.
    func load(_ t: AviTrack) {   // internal (was private): AviResume.swift restores through it
        cancelMix()   // G63
        player.volume = 1
        currentViaWorker = false   // G68
        if let o = endObs { NotificationCenter.default.removeObserver(o); endObs = nil }
        for o in itemObs { NotificationCenter.default.removeObserver(o) }
        itemObs = []
        let useDevice = retries % 2 == 1  // first try: the two workers (as the site); retry: the phone itself first
        Task { [weak self] in
            guard let self else { return }
            var asset: AVURLAsset
            self.loader = nil
            // GF1: an item resolved during the previous song's last seconds starts at once.
            // Retries and cold-start resume always resolve fresh (another source / a seek point).
            var preItem: AVPlayerItem?
            if !useDevice, self.resumeAt == nil, self.pauseAfterLoad == nil,
               let pre = self.preloadedItem, pre.id == t.id,
               AviWorkers.isHealthy || !self.preloadedViaWorker {   // G68: a worker-sourced preloaded item is skipped while the worker is sick
                preItem = pre.item
                self.preloadedItem = nil
                self.currentViaWorker = self.preloadedViaWorker
                self.loader = self.nextLoader   // the stream's loader must outlive the handoff
                self.nextLoader = nil
            }
            var chosen: AVURLAsset?
            if preItem == nil, useDevice, let f = await YTExtract.resolve(t.id) {
                let l = YTLoader(f)
                self.loader = l
                let a = AVURLAsset(url: URL(string: "avitube://stream.mp4")!)
                a.resourceLoader.setDelegate(l, queue: DispatchQueue(label: "avi.loader"))
                chosen = a
            }
            if preItem == nil, chosen == nil, AviWorkers.isHealthy {   // G68: sick window -> straight to the phone's own extraction, no 12 s probes or trickling URLs
                var w = AviPreload.cachedWorker(t.id)        // prepared source, like the site's loadTrack cache check
                if w == nil { w = (retries == 0 && self.resumeAt == nil) ? AviWorkers.url(AviWorkers.hosts[1], t.id) : await AviWorkers.pick(t.id) }   // G52: first try plays at once from the audio worker, no pre-probe; any failure falls to the probed path
                if let w { chosen = AVURLAsset(url: w); self.currentViaWorker = true }
            }
            if preItem == nil, chosen == nil, !useDevice, let f = await YTExtract.resolve(t.id) {
                let l = YTLoader(f)
                self.loader = l
                let a = AVURLAsset(url: URL(string: "avitube://stream.mp4")!)
                a.resourceLoader.setDelegate(l, queue: DispatchQueue(label: "avi.loader"))
                chosen = a
            }
            if preItem == nil, chosen == nil, !AviWorkers.isHealthy {
                // G71b (user 08:03, "songs that never play"): the sick window skipped the worker rungs and the
                // phone's own extraction found nothing (cipher-only videos) - one probed worker shot before the
                // plain fallback: slow beats silent.
                if let w = await AviWorkers.lastResort(t.id) { chosen = AVURLAsset(url: w); self.currentViaWorker = true }
            }
            asset = chosen ?? AVURLAsset(url: AviAPI.audioURL(t.id))
            // playback-resilience.js coldNote: a cold song can take several seconds - say so
            // after 2.5 s instead of looking frozen. Cleared by the readyToPlay branch
            // (message = nil) or by failed(). Never overwrites the retry message.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.loading, self.current?.id == t.id, self.position < 0.2, self.message == nil {
                    self.message = "טוען שיר חדש..."
                }
            }
            guard self.current?.id == t.id else { return }
            let item = preItem ?? AVPlayerItem(asset: asset)
            self.player.replaceCurrentItem(with: item)
            self.installItemObservers(item, for: t)   // G63
            if let at = self.pauseAfterLoad {
                self.pauseAfterLoad = nil
                self.loading = false
                _ = await self.player.seek(to: CMTime(seconds: at, preferredTimescale: 600))
                self.position = at
                self.updateNowPlaying(t)
                return
            }
            if let at = self.resumeAt, at > 1 {
                self.resumeAt = nil
                await self.player.seek(to: CMTime(seconds: at, preferredTimescale: 600))
            }
            self.player.play()
            self.isPlaying = true
        }
    }
    // G51: the source broke in the middle. Never another song: reload the SAME song from the same second.
    private func workerFailed() {   // G68
        guard currentViaWorker else { return }
        AviWorkers.markBad()
        if preloadedViaWorker { preloadedItem = nil; nextLoader = nil }   // do not lock the next song into the sick worker
    }
    private func recoverMidSong(_ t: AviTrack, at pos: Double) {
        workerFailed()   // G68
        // GF1: retries exhausted at 90%+ of the song - it ended for the listener, advance like a natural end.
        guard midRecoveries < 5, pos.isFinite else {
            if pos.isFinite {
                let meta = Double(t.dur)
                if meta > 40, pos >= meta * 0.9 { next(auto: true); return }
                failed(t)
            }
            return
        }
        midRecoveries += 1
        AviPreload.drop(t.id)
        resumeAt = pos
        retries += 1   // alternates source: worker, then the phone's own extraction
        loading = true
        load(t)
    }
    // A song that won't play is never swapped for another song: retry the same one, then say so.
    private func failed(_ t: AviTrack) {
        workerFailed()   // G68
        AviPreload.drop(t.id)
        guard current?.id == t.id else { return }
        if position > 2, resumeAt == nil { resumeAt = position }   // G51: a break mid-song resumes there, not from 0
        if retries < 3 {
            retries += 1
            message = nil   // G65 (user 00:04): retries run silently - no failure/loading text
            Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if self.current?.id == t.id { self.load(t) } }
        } else {
            // source-health.js: never another song - only another recording of THIS song, at most 6.
            if altAttempts < 6, let list = altList, !list.isEmpty {
                AviFailLog.record(t, stage: "alt-recording", retries: retries, altAttempts: altAttempts,
                                  viaWorker: currentViaWorker, workersHealthy: AviWorkers.isHealthy)   // G71c
                altList = Array(list.dropFirst())
                altAttempts += 1
                retries = 0
                message = nil   // G65: silent
                queue[index] = AviTrack(id: list[0].id, title: t.title, artist: t.artist, dur: t.dur)   // display identity preserved
                load(queue[index])
                return
            }
            if altAttempts < 6, altList == nil {
                message = nil   // G65: silent
                altList = []   // search in flight; re-entries do not re-search
                Task {
                    let alts = await AviAltRec.otherSongRecordings(t).filter { $0.id != t.id }
                    guard self.current?.id == t.id else { return }
                    self.altList = alts
                    self.failed(t)
                }
                return
            }
            loading = false; isPlaying = false
            AviFailLog.record(t, stage: "stopped", retries: retries, altAttempts: altAttempts,
                              viaWorker: currentViaWorker, workersHealthy: AviWorkers.isHealthy)   // G71c: the silent stop, logged for diagnosis
            message = nil   // G65 (user 00:04): no failure text. The song just stops; the mini shows the artist again.
        }
    }
    func toggle() {
        cancelMix(advanceIfEnded: !isPlaying)   // G63: resuming into an item that ended mid-mix advances instead of sitting silent
        if isPlaying { player.pause() } else {
            AviAudio.owner = .music
            configureSession()   // G99: same re-assert on resume (the restored cold-start song plays through here)
            resumedFromColdStart = false
            // G99b (user 19:12, via main; mic ruled out): the silent dead end. When the retry chain gave up
            // (or a restored cold-start song failed), the player keeps a FAILED/nil item and a bare play() on it
            // does NOTHING - no observer fires, no error shows (G65), the song just sits there. A manual play on
            // a dead item now RELOADS the same song from the same second with a FRESH retry chain (never another
            // song, G51; the pauseAfterLoad position is preserved through resumeAt).
            if let t = current, player.currentItem == nil || player.currentItem?.status == .failed {
                retries = 0; altAttempts = 0; altList = nil   // a user-initiated play gets the full chain again
                resumeAt = position > 2 ? position : nil
                midRecoveries = 0
                loading = true
                load(t)   // load() seeks to resumeAt and plays when ready
                return
            }
            NotificationCenter.default.post(name: .aviMusicStarted, object: nil)
            player.play()
        }
        isPlaying.toggle(); updateNowPlayingTime()
    }
    func next(auto: Bool = false) {
        if repeatMode == .one && auto && !queue.isEmpty { seek(0); start(); return }
        if shuffleOn && queue.count > 1 {
            var pick = index
            while pick == index { pick = Int.random(in: queue.indices) }
            index = pick; start(); return
        }
        guard index + 1 < queue.count else {
            if repeatMode == .all && !queue.isEmpty { index = 0; start() } else { isPlaying = false }
            return
        }
        index += 1; start()
    }
    func previous() {
        if position > 3 { seek(0); return }
        guard index > 0 else { seek(0); return }
        index -= 1; start()
    }
    func seek(_ s: Double) {
        cancelMix()   // G63
        player.seek(to: CMTime(seconds: s, preferredTimescale: 600))
        position = s
    }

    // MARK: Lock screen / background
    private func configureSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    private func configureRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .music else { return }; if self?.isPlaying == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .music else { return }; if self?.isPlaying == true { self?.toggle() } }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .music else { return }; self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .music else { return }; self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in guard AviAudio.owner == .music else { return }; self?.seek(e.positionTime) } }
            return .success
        }
    }
    private func updateNowPlaying(_ t: AviTrack) {
        var info: [String: Any] = [MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist,
                                   MPNowPlayingInfoPropertyPlaybackRate: 1.0]
        if t.dur > 0 { info[MPMediaItemPropertyPlaybackDuration] = Double(t.dur) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        Task {
            guard let (d, _) = try? await URLSession.shared.data(from: t.thumb), let img = UIImage(data: d) else { return }
            var cur = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            cur[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = cur
        }
    }
    private func updateNowPlayingTime() {
        var cur = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        cur[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        if duration > 0 { cur[MPMediaItemPropertyPlaybackDuration] = duration }
        cur[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = cur
    }

    // G63: end/stall/failure/status observers for the item that is playing. Extracted so finishAutoMix can attach them
    // to the already-playing incoming item (load() uses the same path).
    private func installItemObservers(_ item: AVPlayerItem, for t: AviTrack) {
        if let o = endObs { NotificationCenter.default.removeObserver(o); endObs = nil }
        for o in itemObs { NotificationCenter.default.removeObserver(o) }
        itemObs = []
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard AviAudio.owner == .music, let self else { return }
                if self.mixPlayer != nil { return }   // G63: the outgoing item ending mid-crossfade is the mix's business; finishAutoMix advances
                // GF1: natural end or early end? The listing's duration (t.dur) can differ from the
                // actual stream by more than the old 8 s window, and the old rule then loop-reloaded
                // the finished song instead of advancing. A stream that reached its own end with
                // ~90%+ of the song played is a natural end. Anything earlier keeps the G51 rule:
                // same song, same position, other source.
                let pos = self.player.currentTime().seconds
                let meta = Double(t.dur)
                let itemDur = self.player.currentItem?.duration.seconds ?? .nan
                let natural = pos.isFinite && (
                    (meta > 40 && pos >= meta - 8) ||
                    (itemDur.isFinite && itemDur > 40 && pos >= itemDur - 8 && itemDur >= meta * 0.9) ||
                    (meta > 40 && pos >= meta * 0.9))
                if !natural, t.dur > 40, pos.isFinite, self.midRecoveries < 5, self.current?.id == t.id {
                    self.recoverMidSong(t, at: pos); return
                }
                self.next(auto: true)
            }
        }
        itemObs.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.current?.id == t.id else { return }
                self.recoverMidSong(t, at: self.player.currentTime().seconds)
            }
        })
        itemObs.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.current?.id == t.id else { return }
                try? await Task.sleep(nanoseconds: 4_000_000_000)   // G68: was 10 s; a trickling (throttled) source made every song sit silent for 10 s before the same-song retry
                guard self.current?.id == t.id, self.isPlaying, self.player.currentItem === item,
                      self.player.timeControlStatus != .playing else { return }
                self.recoverMidSong(t, at: self.player.currentTime().seconds)
            }
        })
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor in
                guard let self else { return }
                if it.status == .readyToPlay { self.loading = false; self.message = nil; self.ensureUpcoming() }   // G64 refill fires here (G68)
                if it.status == .failed { self.failed(t) }
            }
        }
    }

    // MARK: AutoMix (G63, user 00:18)
    // Smooth transition into the next song: the last ~6 s overlap. The outgoing player fades 1->0 while a second
    // AVPlayer starts the GF1-preloaded next item at 0 and fades in (linear ramp, 120 steps). AVQueuePlayer alone
    // cannot crossfade - it only advances gaplessly - so the second player is required either way.
    // Realistic without AVQueuePlayer: two simultaneous AVPlayers mix fine under the .playback audio session, and the
    // GF1 prefetch resolves the next item ~25 s ahead, so at T-6 s it is warm (when it is not, the normal end path runs).
    // UNVERIFIED on device: ramp smoothness, two players through the YT resource loader, Now Playing elapsed time at the swap.
    private var mixPlayer: AVPlayer?
    private var mixTask: Task<Void, Never>?
    private let mixWindow: Double = 6
    private func maybeAutoMix() {
        guard autoMixOn, isPlaying, !loading, !shuffleOn, repeatMode != .one,
              duration > 40, position >= duration - mixWindow,
              mixTask == nil, mixPlayer == nil,
              queue.indices.contains(index + 1),
              let pre = preloadedItem, pre.id == queue[index + 1].id else { return }
        preloadedItem = nil
        let mp = AVPlayer(playerItem: pre.item)
        mp.volume = 0
        mp.play()
        mixPlayer = mp
        let window = mixWindow
        let steps = 120
        mixTask = Task { [weak self] in
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: UInt64(window / Double(steps) * 1_000_000_000))
                guard !Task.isCancelled, let self, let mp = self.mixPlayer else { return }
                let f = Float(i) / Float(steps)
                self.player.volume = 1 - f
                mp.volume = f
            }
            guard !Task.isCancelled, let self else { return }
            self.finishAutoMix()
        }
    }
    private func finishAutoMix() {
        guard let mp = mixPlayer, let item = mp.currentItem, queue.indices.contains(index + 1) else { cancelMix(); return }
        let mixedId = queue[index + 1].id
        let old = player
        if let o = timeObs { old.removeTimeObserver(o); timeObs = nil }
        old.pause()
        mixPlayer = nil
        mixTask = nil
        player = mp
        player.volume = 1
        installTimeObserver()
        loader = nextLoader   // the pre-resolved stream's loader must outlive the handoff (same rule as GF1)
        nextLoader = nil
        // the user may have reordered during the fade: land on the mixed song's occurrence, not blindly +1
        index = ((index + 1)..<queue.count).first(where: { queue[$0].id == mixedId }) ?? (index + 1)
        guard let t = current else { return }
        installItemObservers(item, for: t)
        loading = false
        isPlaying = true
        lib.history.removeAll { $0.id == t.id }
        lib.history.insert(t, at: 0)
        if lib.history.count > 200 { lib.history.removeLast(lib.history.count - 200) }
        prepareUpcoming()
        ensureUpcoming()   // G64: top the queue back up to 10 ahead
        updateNowPlaying(t)
    }
    private func cancelMix(advanceIfEnded: Bool = false) {
        guard mixPlayer != nil || mixTask != nil else { return }
        mixTask?.cancel()
        mixTask = nil
        mixPlayer?.pause()
        mixPlayer = nil
        player.volume = 1
        // an item that reached its end while the fade owned the transition gets no DidPlayToEnd handling (the observer
        // ignores it mid-mix); on resume, advance instead of sitting at a silent end
        if advanceIfEnded, duration > 40, position >= duration - 0.6 { next(auto: true) }
    }
}

enum AviRepeat { case off, all, one }
