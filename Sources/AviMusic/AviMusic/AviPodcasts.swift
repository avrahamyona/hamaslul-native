import SwiftUI
import AVFoundation
import MediaPlayer

// Podcasts tab. Catalog: Apple's public iTunes Search API (free, no account), same source as the site's avi-extras.js.
// Episodes play in their own AVPlayer; starting an episode pauses Avi Music, and starting a song is up to the user.

struct PodShow: Codable, Identifiable, Hashable {
    var id: Int
    var name: String
    var author: String
    var art: String
}
struct PodEpisode: Codable, Identifiable, Hashable {
    var id: Int
    var title: String
    var url: String
    var date: String
    var secs: Int
    var desc: String
    var art: String
    var show: String
}

@MainActor
final class PodModel: ObservableObject {
    static let shared = PodModel()
    @Published var subscribed: [PodShow] = []
    @Published var results: [PodShow] = []
    @Published var episodes: [PodEpisode] = []
    @Published var busy = false
    @Published var error: String?
    @Published var now: PodEpisode?
    @Published var playing = false
    @Published var position: Double = 0
    @Published var duration: Double = 0
    private let player = AVPlayer()
    private var timeObs: Any?
    private var positions: [String: Double] = [:]
    private let ud = UserDefaults.standard

    init() {
        NotificationCenter.default.addObserver(forName: .aviMusicStarted, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.pause() }
        }
        registerRemote()
        if let d = ud.data(forKey: "avi.pod.subs"), let v = try? JSONDecoder().decode([PodShow].self, from: d) { subscribed = v }
        if let p = ud.dictionary(forKey: "avi.pod.pos") as? [String: Double] { positions = p }
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self, let e = self.now else { return }
                self.position = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 { self.duration = d }
                self.positions[String(e.id)] = self.position
                self.ud.set(self.positions, forKey: "avi.pod.pos")
            }
        }
    }

    private func getJSON(_ s: String) async -> [[String: Any]] {
        guard let u = URL(string: s), let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return (j["results"] as? [[String: Any]]) ?? []
    }
    private func show(_ r: [String: Any]) -> PodShow? {
        guard let id = r["collectionId"] as? Int else { return nil }
        return PodShow(id: id, name: (r["collectionName"] as? String) ?? "", author: (r["artistName"] as? String) ?? "",
                       art: (r["artworkUrl600"] as? String) ?? (r["artworkUrl100"] as? String) ?? "")
    }
    func search(_ q: String) async {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let e = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }
        busy = true; error = nil
        let r = await getJSON("https://itunes.apple.com/search?media=podcast&entity=podcast&limit=24&country=IL&term=\(e)")
        results = r.compactMap(show)
        if results.isEmpty { error = "לא נמצאו פודקאסטים" }
        busy = false
    }
    func load(_ s: PodShow) async {
        busy = true; error = nil; episodes = []
        let r = await getJSON("https://itunes.apple.com/lookup?id=\(s.id)&entity=podcastEpisode&limit=200&country=IL")
        episodes = r.compactMap { x -> PodEpisode? in
            guard (x["kind"] as? String) == "podcast-episode", let id = x["trackId"] as? Int,
                  let url = x["episodeUrl"] as? String else { return nil }
            return PodEpisode(id: id, title: (x["trackName"] as? String) ?? "", url: url,
                              date: String(((x["releaseDate"] as? String) ?? "").prefix(10)),
                              secs: ((x["trackTimeMillis"] as? Int) ?? 0) / 1000,
                              desc: (x["description"] as? String) ?? "",
                              art: (x["artworkUrl600"] as? String) ?? s.art, show: s.name)
        }
        if episodes.isEmpty { error = "אין פרקים זמינים" }
        busy = false
    }
    func isSubscribed(_ s: PodShow) -> Bool { subscribed.contains { $0.id == s.id } }
    func toggleSub(_ s: PodShow) {
        if let i = subscribed.firstIndex(where: { $0.id == s.id }) { subscribed.remove(at: i) } else { subscribed.insert(s, at: 0) }
        if let d = try? JSONEncoder().encode(subscribed) { ud.set(d, forKey: "avi.pod.subs") }
    }
    func play(_ e: PodEpisode) {
        guard let u = URL(string: e.url) else { return }
        AviAudio.owner = .podcast
        NotificationCenter.default.post(name: .aviPodStarted, object: nil)
        now = e; duration = Double(e.secs)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.replaceCurrentItem(with: AVPlayerItem(url: u))
        if let p = positions[String(e.id)], p > 5, p < Double(e.secs) - 10 { player.seek(to: CMTime(seconds: p, preferredTimescale: 600)) }
        player.play(); playing = true
        var info: [String: Any] = [MPMediaItemPropertyTitle: e.title, MPMediaItemPropertyArtist: e.show]
        info[MPMediaItemPropertyPlaybackDuration] = Double(e.secs)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    private func registerRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .podcast, self?.playing == false else { return }; self?.toggle() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .podcast, self?.playing == true else { return }; self?.toggle() }; return .success }
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .podcast else { return }; self?.skip(30) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in guard AviAudio.owner == .podcast else { return }; self?.skip(-15) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in guard AviAudio.owner == .podcast else { return }; self?.player.seek(to: CMTime(seconds: e.positionTime, preferredTimescale: 600)) } }
            return .success
        }
    }
    func toggle() {
        if playing { player.pause() } else {
            AviAudio.owner = .podcast
            NotificationCenter.default.post(name: .aviPodStarted, object: nil)
            player.play()
        }
        playing.toggle()
    }
    func skip(_ s: Double) { player.seek(to: CMTime(seconds: max(0, position + s), preferredTimescale: 600)) }
    func pause() { if playing { player.pause(); playing = false } }
    func progress(_ e: PodEpisode) -> Double {
        guard e.secs > 0, let p = positions[String(e.id)] else { return 0 }
        return min(1, p / Double(e.secs))
    }
}

struct PodArt: View {
    let url: String
    var size: CGFloat = 56
    var body: some View {
        AsyncImage(url: URL(string: url)) { i in i.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
            .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size / 6))
    }
}

struct PodcastsTab: View {
    @EnvironmentObject var m: AviModel
    @ObservedObject private var pod = PodModel.shared
    @State private var q = ""
    var body: some View {
        NavigationStack {
            List {
                if !pod.results.isEmpty {
                    Section("תוצאות") { ForEach(pod.results) { s in showRow(s) } }
                } else if !pod.subscribed.isEmpty {
                    Section("העוקבים שלי") { ForEach(pod.subscribed) { s in showRow(s) } }
                } else if !pod.busy {
                    Text("חפש פודקאסט כדי להתחיל").foregroundStyle(.secondary)
                }
                if let e = pod.error { Text(e).foregroundStyle(.secondary) }
            }
            .listStyle(.plain)
            .overlay { if pod.busy { ProgressView() } }
            .navigationTitle("פודקאסטים")
            .searchable(text: $q, prompt: "חיפוש פודקאסטים")
            .onSubmit(of: .search) { Task { await pod.search(q) } }
            .onChange(of: q) { v in if v.isEmpty { pod.results = [] } }
            .safeAreaInset(edge: .bottom) { if pod.now != nil { player } }
        }
    }
    private func showRow(_ s: PodShow) -> some View {
        NavigationLink { ShowPage(show: s, pod: pod) } label: {
            HStack(spacing: 12) {
                PodArt(url: s.art, size: 60)
                VStack(alignment: .leading) {
                    Text(s.name).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                    Text(s.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
    private var player: some View {
        VStack(spacing: 6) {
            if let e = pod.now {
                Text(e.title).font(.footnote.weight(.semibold)).lineLimit(1)
                ProgressView(value: pod.duration > 0 ? min(1, pod.position / pod.duration) : 0).tint(aviRed)
                HStack(spacing: 34) {
                    Button { pod.skip(-15) } label: { Image(systemName: "gobackward.15") }
                    Button { pod.toggle() } label: { Image(systemName: pod.playing ? "pause.fill" : "play.fill").font(.title2) }
                    Button { pod.skip(30) } label: { Image(systemName: "goforward.30") }
                }.foregroundStyle(.primary)
            }
        }
        .padding(10).frame(maxWidth: .infinity).background(.ultraThinMaterial)
    }
}

struct ShowPage: View {
    let show: PodShow
    @ObservedObject var pod: PodModel
    @EnvironmentObject var m: AviModel
    var body: some View {
        List {
            HStack(spacing: 14) {
                PodArt(url: show.art, size: 96)
                VStack(alignment: .leading, spacing: 6) {
                    Text(show.name).font(.headline)
                    Text(show.author).font(.subheadline).foregroundStyle(.secondary)
                    Button(pod.isSubscribed(show) ? "עוקב" : "עקוב") { pod.toggleSub(show) }
                        .buttonStyle(.borderedProminent).tint(aviRed)
                }
            }
            ForEach(pod.episodes) { e in
                Button {
                    if m.isPlaying { m.toggle() }
                    pod.play(e)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e.date).font(.caption).foregroundStyle(.secondary)
                        Text(e.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(pod.now?.id == e.id ? aviRed : .primary).lineLimit(2)
                        Text(e.desc).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        HStack {
                            Text("\(e.secs / 60) דק׳").font(.caption2).foregroundStyle(.secondary)
                            if pod.progress(e) > 0 { ProgressView(value: pod.progress(e)).tint(aviRed).frame(width: 60) }
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
        .overlay { if pod.busy { ProgressView() } }
        .navigationTitle(show.name).navigationBarTitleDisplayMode(.inline)
        .task { await pod.load(show) }
    }
}
