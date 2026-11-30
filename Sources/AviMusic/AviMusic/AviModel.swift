import SwiftUI
import AVFoundation
import MediaPlayer

struct AviLibrary: Codable, Equatable {
    var liked: [AviTrack] = []
    var history: [AviTrack] = []
}

@MainActor
final class AviModel: ObservableObject {
    @Published var lib = AviLibrary() { didSet { save() } }
    @Published var queue: [AviTrack] = []
    @Published var index = 0
    @Published var isPlaying = false
    @Published var loading = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var message: String?

    private let player = AVPlayer()
    private var timeObs: Any?
    private var endObs: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var retries = 0

    var current: AviTrack? { queue.indices.contains(index) ? queue[index] : nil }

    private var libURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("avi-library.json")
    }
    init() {
        if let d = try? Data(contentsOf: libURL), let v = try? JSONDecoder().decode(AviLibrary.self, from: d) { lib = v }
        configureSession()
        configureRemote()
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.position = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 { self.duration = d }
                self.updateNowPlayingTime()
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

    // MARK: Playback
    // Tapping a song plays it, then queues different similar songs (like Apple Music autoplay, per the site spec).
    func play(_ t: AviTrack, in list: [AviTrack]? = nil) {
        if let list, list.count > 1, let i = list.firstIndex(of: t) {
            queue = list; index = i
        } else {
            queue = [t]; index = 0
            Task { [weak self] in
                let rel = await AviAPI.related(to: t)
                guard let self, self.current?.id == t.id else { return }
                self.queue.append(contentsOf: rel)
            }
        }
        start()
    }
    func playNext(_ t: AviTrack) {
        if queue.isEmpty { play(t) } else { queue.insert(t, at: min(index + 1, queue.count)) }
    }
    func jump(to i: Int) { guard queue.indices.contains(i) else { return }; index = i; start() }

    private func start() {
        guard let t = current else { return }
        retries = 0
        message = nil
        loading = true; position = 0; duration = Double(t.dur)
        lib.history.removeAll { $0.id == t.id }
        lib.history.insert(t, at: 0)
        if lib.history.count > 200 { lib.history.removeLast(lib.history.count - 200) }
        load(t)
        updateNowPlaying(t)
    }
    private func load(_ t: AviTrack) {
        if let o = endObs { NotificationCenter.default.removeObserver(o) }
        let item = AVPlayerItem(url: AviAPI.audioURL(t.id))
        player.replaceCurrentItem(with: item)
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.next() }
        }
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor in
                guard let self else { return }
                if it.status == .readyToPlay { self.loading = false }
                if it.status == .failed { self.failed(t) }
            }
        }
        player.play()
        isPlaying = true
    }
    // A song that won't play is never swapped for another song: retry the same one, then say so.
    private func failed(_ t: AviTrack) {
        guard current?.id == t.id else { return }
        if retries < 3 {
            retries += 1
            message = "מחפש הקלטה אחרת"
            Task { try? await Task.sleep(nanoseconds: 1_500_000_000); if self.current?.id == t.id { self.load(t) } }
        } else {
            loading = false; isPlaying = false
            message = "השיר לא זמין כרגע במקורות הישירים. לא עברנו לשיר אחר."
        }
    }
    func toggle() {
        if isPlaying { player.pause() } else { player.play() }
        isPlaying.toggle(); updateNowPlayingTime()
    }
    func next() {
        guard index + 1 < queue.count else { isPlaying = false; return }
        index += 1; start()
    }
    func previous() {
        if position > 5 { seek(0); return }
        guard index > 0 else { seek(0); return }
        index -= 1; start()
    }
    func seek(_ s: Double) {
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
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == true { self?.toggle() } }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in self?.seek(e.positionTime) } }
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
}
