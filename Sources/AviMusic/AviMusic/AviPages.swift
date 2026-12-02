import SwiftUI
import Speech
import AVFoundation

struct Cover: View {
    let url: URL?
    var size: CGFloat
    var round = false
    var drift = false   // G62: slow Ken Burns pan+zoom inside the frame (home/search cards; user 00:08)
    var body: some View {
        AsyncImage(url: url) { ph in
            switch ph {
            case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
            default: AviTheme.placeholder.overlay(Image(systemName: round ? "person.fill" : "square.stack").foregroundStyle(.secondary))
            }
        }
        .aviDrift(active: drift)
        .frame(width: size, height: size).clipped()
        .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
    }
}

struct ReleaseShelf: View {
    let title: String
    let items: [AviAlbumRef]
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title3.bold()).padding(.horizontal, 16).aviFadeIn()
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { a in
                            NavigationLink(value: a) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Cover(url: a.thumb, size: 150, drift: true)
                                    Text(a.title).font(.footnote).lineLimit(2).frame(width: 150, alignment: .leading)
                                    Text(a.year.isEmpty ? a.artistName : a.year).font(.caption2).foregroundStyle(.secondary)
                                }
                            }.buttonStyle(.aviPress)
                        }
                    }.padding(.horizontal, 16).scrollTargetLayout()
                }.scrollTargetBehavior(.viewAligned).aviFadeIn()
            }
        }
    }
}

// G41: ArtistView replaced by AviArtistPage.swift (same struct name/signature).

// G53: AlbumView lives in AviAlbumPage.swift.

extension View {
    func aviDestinations() -> some View {
        // G61: zoom destinations join only where a stack set .aviZoomNS (home); elsewhere they are a no-op.
        self.navigationDestination(for: AviArtist.self) { ArtistView(artist: $0).aviZoomDestination(id: "artist-\($0.id)") }
            .navigationDestination(for: AviAlbumRef.self) { AlbumView(ref: $0).aviZoomDestination(id: "album-\($0.id)") }
    }
}

struct AviSearchB: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    @State private var q = ""
    @State private var songs: [AviTrack] = []
    @State private var artists: [AviArtist] = []
    @State private var albums: [AviAlbumRef] = []
    @State private var busy = false
    @State private var searched = false
    @State private var filter: AviSearchFilter = .all
    @State private var debounceTask: Task<Void, Never>?   // G73א: as-you-type debounce, restarted on every keystroke
    @State private var searchTask: Task<Void, Never>?     // G73א: the in-flight search; cancelled by the next keystroke
    @State private var lastTerm = ""                      // G73: the term the visible results belong to (echo guard)
    @FocusState private var fieldFocused: Bool   // G69: the only focus path is an explicit tap on the field
    @State private var suggestions: [String] = []      // G90: live suggestions in the typing state
    @State private var sourceLib = false               // G90: the "הספרייה שלך" source (library-only results)
    @StateObject private var voice = AviVoiceSearch()  // G90: the field's mic button
    private var searching: Bool { fieldFocused || searched || !q.isEmpty }   // the mock's active states (typing / recents)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AviScrollProbe()
                    // G69 (user 07:52): custom top field replaces .searchable. Entering the search page must NEVER
                    // raise the keyboard (the system auto-activated .searchable on tab entry); the field lives at the
                    // top of the page and focuses only when tapped. Styled like Apple's capsule field.
                    // G90 (user 17:44, approved mock): magnifier at the RIGHT end, Apple's placeholder text, a mic at
                    // the left end (X replaces it once there is text), and a "ביטול" that narrows the field.
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(.secondary)
                            TextField("אמנים, שירים, מילים ועוד", text: $q)
                                .focused($fieldFocused)
                                .submitLabel(.search)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .onSubmit { submit() }
                            if !q.isEmpty {
                                Button { q = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary) }
                            } else if voice.available {
                                Button { voice.toggle(onText: { q = $0 }, onDone: { if !q.trimmingCharacters(in: .whitespaces).isEmpty { submit() } }) } label: {
                                    Image(systemName: voice.hearing ? "mic.fill" : "mic").font(.system(size: 16)).foregroundStyle(voice.hearing ? aviRed : .secondary)
                                }
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 9)
                        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        // G93 (user 19:05, via main): ביטול sits at the field's LEFT (trailing) end, as in the approved
                        // mock and Apple - it was on the wrong side. The field narrows as it slides in.
                        if searching {
                            Button("ביטול") { cancel() }.font(.system(size: 16)).foregroundStyle(aviRed)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 16)
                    .animation(.easeInOut(duration: 0.2), value: searching)
                    if searching { sourcePicker.transition(.opacity) }   // mock 2: "אבי מיוזיק" / "הספרייה שלך" under the field
                    if sourceLib && !q.isEmpty { libraryResults }
                    else if !searched {
                        if searching && !q.isEmpty { suggestionList.transition(.opacity) }   // typing: live suggestions (mock 2)
                        else { AviSearchHome(showRecents: searching) { s in pick(s) }.transition(.opacity) }   // rest: categories only (mock 1); focused-empty: recents (mock 3)
                    }
                    if !sourceLib && searched && (!songs.isEmpty || !albums.isEmpty || !artists.isEmpty) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(AviSearchFilter.allCases, id: \.self) { f in
                                    Button { filter = f } label: { Text(f.label).searchChip(active: filter == f) }
                                }
                            }.padding(.horizontal, 16)
                        }.animation(.easeInOut(duration: 0.15), value: filter)
                    }
                    if busy && !sourceLib { ProgressView().frame(maxWidth: .infinity).transition(.opacity) }
                    if !sourceLib && searched && !busy && songs.isEmpty && artists.isEmpty && albums.isEmpty { Text("לא נמצאו תוצאות").foregroundStyle(.secondary).padding(16) }
                    if !sourceLib, let a = artists.first, filter.showsArtists {
                        NavigationLink(value: a) {
                            HStack(spacing: 12) {
                                Cover(url: a.avatar, size: 64, round: true)
                                VStack(alignment: .leading) { Text(a.name).font(.headline); Text("אמן").font(.caption).foregroundStyle(.secondary) }
                                Spacer(); Image(systemName: "chevron.left").foregroundStyle(.secondary)
                            }.padding(.horizontal, 16).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    if !sourceLib && filter.showsAlbums { ReleaseShelf(title: "אלבומים", items: albums) }
                    if !sourceLib && !songs.isEmpty, filter.showsSongs {
                        Text("שירים").font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(songs) { t in TrackRow(t: t, list: [t]).padding(.horizontal, 16) }
                    }
                    if !sourceLib && artists.count > 1, filter.showsArtists {
                        Text("אמנים נוספים").font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(artists.dropFirst().prefix(6)) { a in
                            NavigationLink(value: a) {
                                HStack(spacing: 12) { Cover(url: a.avatar, size: 44, round: true); Text(a.name); Spacer() }
                                    .padding(.horizontal, 16).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(.bottom, 190)
            }
            .navigationTitle("חיפוש")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Image(systemName: "person.crop.circle.fill").font(.system(size: 30)).foregroundStyle(aviRed) } }   // G90 mock 1: profile circle like Apple (no action, as on the home page)
            .aviTracksScroll(chrome)
            .onChange(of: q) { _, newValue in typed(newValue) }
            .onReceive(NotificationCenter.default.publisher(for: .aviFocusSearchField)) { _ in fieldFocused = true }   // G77/mock3: re-tap on the search tab opens the field
            .aviDestinations()
        }
    }

    // G90 (user 17:44, approved mock): the typing state shows Apple's LIVE SUGGESTIONS (debounced /suggestions,
    // recent searches as the fallback); results land on submit or a suggestion tap. This RETIRES G73א's
    // as-you-type results trigger (the debounce, cancellation and echo guard stay). Reported to main.
    private func typed(_ raw: String) {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s == lastTerm && !s.isEmpty { return }   // programmatic echo of the current term (recent-query tap / submit set q)
        debounceTask?.cancel()
        searchTask?.cancel()
        if s.isEmpty { searched = false; busy = false; songs = []; artists = []; albums = []; suggestions = []; lastTerm = ""; return }
        lastTerm = s
        if searched { searched = false; busy = false }   // editing after results returns to suggestions, like Apple
        guard !sourceLib else { return }   // the library source filters live, no suggestions (like Apple)
        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            var list = await AviAPI.suggestions(s)
            if list.isEmpty {   // fallback: recent searches matching the text
                let recents = UserDefaults.standard.stringArray(forKey: "aviRecentSearches") ?? []
                list = recents.filter { $0.hasPrefix(s) || $0.contains(s) }
            }
            suggestions = Array(list.prefix(8))
        }
    }

    private func submit() {
        let s = q.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        debounceTask?.cancel()
        startSearch(s, remember: true)   // ESTIMATE choice: only an explicit submit enters the recent-queries list, so typing bursts do not flood it
    }

    private func pick(_ s: String) {   // a tap on a recent query / suggestion
        debounceTask?.cancel()
        searchTask?.cancel()
        sourceLib = false
        lastTerm = s   // set before q, so the typed() echo guard skips the programmatic change
        q = s
        startSearch(s, remember: false)   // already on the recent list
    }

    // G90 mock 2: "ביטול" returns to the rest state.
    private func cancel() {
        debounceTask?.cancel(); searchTask?.cancel()
        q = ""; suggestions = []; searched = false; busy = false; sourceLib = false
        songs = []; artists = []; albums = []; lastTerm = ""
        fieldFocused = false
        voice.stop()
    }

    // G90 mock 2: the source picker. ESTIMATE label: the mock draws "Apple Music"; ours is the app's own catalog.
    private var sourcePicker: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            sourceChip("אבי מיוזיק", active: !sourceLib) { sourceLib = false }
            sourceChip("הספרייה שלך", active: sourceLib) { sourceLib = true }
            Spacer(minLength: 0)
        }
    }
    private func sourceChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.primary)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(active ? aviRed : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(active ? Color.clear : Color.secondary.opacity(0.4), lineWidth: 1))
        }.buttonStyle(.plain)
    }

    // G90 mock 2: live suggestions - magnifier at the row's right; the small arrow at the left fills the field
    // without searching. A row tap searches.
    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions, id: \.self) { s in
                HStack(spacing: 8) {
                    Button { pick(s) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).frame(width: 24)
                            Text(s).foregroundStyle(.primary).lineLimit(1)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { q = s } label: { Image(systemName: "arrow.up.left").foregroundStyle(.secondary).frame(width: 30, height: 30) }.buttonStyle(.plain)
                }.padding(.horizontal, 20).padding(.vertical, 7)
            }
        }.aviFadeIn()
    }

    // G90: the "הספרייה שלך" source - a live filter of the library's songs (like Apple's library tab).
    private var libraryResults: some View {
        let key = AviAPI.norm(q)
        let hits = m.lib.liked.filter { AviAPI.norm($0.title).contains(key) || AviAPI.norm($0.artist).contains(key) }
        return VStack(alignment: .leading, spacing: 10) {
            if hits.isEmpty { Text("אין תוצאות בספרייה").foregroundStyle(.secondary).padding(20) }
            ForEach(hits) { t in TrackRow(t: t, list: hits).padding(.horizontal, 16) }
        }
    }

    // G73ב: each section renders the moment its own call returns - nothing waits for the slowest source.
    // G73ד: the last 30 searches (1h) are cached in memory; a repeat or a backspace lands instantly.
    // G73 (user 8:25): the lyric chain ("שיר מתוך מילים") is REMOVED from the regular search entirely.
    private func startSearch(_ s: String, remember: Bool) {
        if remember { AviSearchHome.remember(s) }
        searched = true
        lastTerm = s
        if let hit = AviSearchCache.get(s) {
            songs = hit.songs; artists = hit.artists; albums = hit.albums
            busy = false
            return
        }
        busy = true
        songs = []; artists = []; albums = []
        searchTask = Task {
            async let alb = AviAPI.searchAlbums(s)
            async let art = AviAPI.searchArtists(s)
            async let sng = AviAPI.search(s)
            let rb = await alb; guard !Task.isCancelled else { return }
            albums = rb
            let ra = await art; guard !Task.isCancelled else { return }
            artists = ra
            let rc = await sng; guard !Task.isCancelled else { return }
            songs = rc
            busy = false
            AviSearchCache.put(s, songs: rc, artists: ra, albums: rb)
        }
    }
}

// G73ד: in-memory cache of the last 30 searches, keyed by the normalized query, 1h TTL (ESTIMATE values).
private enum AviSearchCache {
    struct Hit { var songs: [AviTrack]; var artists: [AviArtist]; var albums: [AviAlbumRef]; var at: Date }
    private static var hits: [String: Hit] = [:]
    private static var order: [String] = []
    static func get(_ s: String) -> Hit? {
        let k = AviAPI.norm(s)
        guard let h = hits[k], Date().timeIntervalSince(h.at) < 3600 else { return nil }
        return h
    }
    static func put(_ s: String, songs: [AviTrack], artists: [AviArtist], albums: [AviAlbumRef]) {
        let k = AviAPI.norm(s)
        guard !k.isEmpty else { return }
        hits[k] = Hit(songs: songs, artists: artists, albums: albums, at: Date())
        order.removeAll { $0 == k }; order.append(k)
        while order.count > 30 { hits.removeValue(forKey: order.removeFirst()) }
    }
}

// G27: Apple Music-style filter chips (#41/#24). Filtering hides sections in place; it never
// re-runs the search. No playlists chip: the native API has no playlist search (mock deviation).
private enum AviSearchFilter: CaseIterable {
    case all, songs, albums, artists
    var label: String {
        switch self { case .all: return "הכל"; case .songs: return "שירים"; case .albums: return "אלבומים"; case .artists: return "אמנים" }
    }
    var showsSongs: Bool { self == .all || self == .songs }
    var showsAlbums: Bool { self == .all || self == .albums }
    var showsArtists: Bool { self == .all || self == .artists }
}

private extension Text {
    func searchChip(active: Bool) -> some View {
        self.font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? .white : .primary)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(active ? aviRed : Color(.secondarySystemBackground))
            .clipShape(Capsule())
    }
}

// G90 (user 17:44, approved mock): voice search from the field's mic button. On-device Speech (he-IL);
// free, no account. REQUIRES the builder to add NSSpeechRecognitionUsageDescription and
// NSMicrophoneUsageDescription to Info.plist - `available` self-hides the mic until both keys exist,
// because asking for authorization without them crashes the app.
@MainActor final class AviVoiceSearch: ObservableObject {
    @Published private(set) var hearing = false
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "he-IL"))

    var available: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil &&
        Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil
    }

    func toggle(onText: @escaping (String) -> Void, onDone: @escaping () -> Void) {
        if hearing { stop(); onDone(); return }
        guard available, let recognizer, recognizer.isAvailable else { return }
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { return }
            AVAudioApplication.requestRecordPermission { granted in
                guard granted else { return }
                Task { @MainActor in self.begin(onText: onText, onDone: onDone) }
            }
        }
    }

    private func begin(onText: @escaping (String) -> Void, onDone: @escaping () -> Void) {
        let engine = AVAudioEngine(); self.engine = engine
        let request = SFSpeechAudioBufferRecognitionRequest(); self.request = request
        request.shouldReportPartialResults = true
        // G99 (user 19:12, via main): .record STOLE the session from the player - after one dictation every
        // song failed silently (G65 hides the error). .playAndRecord lets playback continue (ducked) while
        // dictating, and stop() hands the session back. .defaultToSpeaker keeps the mic from routing to the receiver.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true)
        task = recognizer?.recognitionTask(with: request) { result, error in
            if let text = result?.bestTranscription.formattedString { Task { @MainActor in onText(text) } }
            if error != nil || (result?.isFinal ?? false) { Task { @MainActor in self.stop(); onDone() } }
        }
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
        try? engine.start()
        hearing = true
        Task { @MainActor [weak self] in   // a hard cap so the mic never stays open
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if self?.hearing == true { self?.stop(); onDone() }
        }
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0); engine?.stop()
        request?.endAudio(); task?.cancel()
        engine = nil; request = nil; task = nil; hearing = false
        // G99: hand the session back to the player exactly as it configures it (AviModel.configureSession).
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }
}
