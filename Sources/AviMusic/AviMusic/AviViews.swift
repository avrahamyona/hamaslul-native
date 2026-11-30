import SwiftUI

let aviRed = Color(hex: 0xFA2D48)

struct AviRoot: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    @State private var tab = 0
    @State private var showFull = false

    var body: some View {
        TabView(selection: $tab) {
            AviHome(onExit: onExit).tabItem { Label("בית", systemImage: "house.fill") }.tag(0)
            AviSearchB().tabItem { Label("חיפוש", systemImage: "magnifyingglass") }.tag(1)
            AviLibraryView().tabItem { Label("ספריה", systemImage: "music.note.list") }.tag(2)
        }
        .tint(aviRed)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if m.current != nil { MiniPlayer { showFull = true }.padding(.bottom, 49) }
        }
        .sheet(isPresented: $showFull) { FullPlayer() }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.light)
    }
}

struct Art: View {
    let t: AviTrack
    var size: CGFloat
    var body: some View {
        AsyncImage(url: t.thumb) { ph in
            switch ph {
            case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
            default: Color(white: 0.92).overlay(Image(systemName: "music.note").foregroundStyle(.gray))
            }
        }
        .frame(width: size, height: size).clipped()
        .clipShape(RoundedRectangle(cornerRadius: size > 100 ? 14 : 6, style: .continuous))
    }
}

struct TrackRow: View {
    @EnvironmentObject var m: AviModel
    let t: AviTrack
    let list: [AviTrack]
    var body: some View {
        Button { m.play(t, in: list.count > 1 ? list : nil) } label: {
            HStack(spacing: 12) {
                Art(t: t, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.system(size: 16)).foregroundStyle(m.current?.id == t.id ? aviRed : .primary).lineLimit(1)
                    Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Menu {
                    Button { m.toggleLike(t) } label: { Label(m.isLiked(t) ? "הסר מהאהובים" : "אהבתי", systemImage: m.isLiked(t) ? "heart.slash" : "heart") }
                    Button { m.playNext(t) } label: { Label("נגן הבא", systemImage: "text.insert") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 32, height: 32) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct AviHome: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    private let moods: [(String, String)] = [
        ("מוזיקה ים תיכונית", "מוזיקה פופ ים תיכונית"), ("מוזיקה ערבית", "מוזיקה ערבית אמיתית"),
        ("מוזיקה יהודית", "מוזיקה יהודית"), ("שירי שבת", "שירי שבת"), ("שירים לפי מצב רוח", "שירים רגועים")]
    @State private var picked: [AviTrack] = []
    @State private var pickedTitle = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("בית").font(.system(size: 34, weight: .heavy)).padding(.horizontal, 16)
                    if !m.lib.history.isEmpty {
                        Text("האזנה אחרונה").font(.title3.bold()).padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(m.lib.history.prefix(15)) { t in
                                    Button { m.play(t) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Art(t: t, size: 140)
                                            Text(t.title).font(.footnote).lineLimit(1).frame(width: 140, alignment: .leading)
                                            Text(t.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1).frame(width: 140, alignment: .leading)
                                        }
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.horizontal, 16)
                        }
                    }
                    Text("תחנות לפי סגנון").font(.title3.bold()).padding(.horizontal, 16)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(moods, id: \.0) { mood in
                            Button { run(mood) } label: {
                                Text(mood.0).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 80)
                                    .background(LinearGradient(colors: [aviRed, Color(hex: 0xFF7A59)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                    if busy { ProgressView().frame(maxWidth: .infinity) }
                    if !picked.isEmpty {
                        Text(pickedTitle).font(.title3.bold()).padding(.horizontal, 16)
                        ForEach(picked) { t in TrackRow(t: t, list: picked).padding(.horizontal, 16) }
                    }
                }
                .padding(.bottom, 90)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onExit) { Label("חיים שלי", systemImage: "square.grid.2x2") }.tint(aviRed)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .aviDestinations()
        }
    }
    private func run(_ mood: (String, String)) {
        busy = true; pickedTitle = mood.0
        Task {
            let r = await AviAPI.search(mood.1)
            picked = Array(r.filter { $0.dur > 60 && $0.dur < 600 }.prefix(30))
            busy = false
        }
    }
}

struct AviSearch: View {
    @EnvironmentObject var m: AviModel
    @State private var q = ""
    @State private var results: [AviTrack] = []
    @State private var busy = false
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List {
                if busy { ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden) }
                if searched && !busy && results.isEmpty { Text("לא נמצאו תוצאות").foregroundStyle(.secondary) }
                ForEach(results) { t in TrackRow(t: t, list: [t]) }
            }
            .listStyle(.plain)
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
            .navigationTitle("חיפוש")
            .searchable(text: $q, prompt: "שירים, אמנים")
            .onSubmit(of: .search) {
                let s = q.trimmingCharacters(in: .whitespaces)
                guard !s.isEmpty else { return }
                busy = true; searched = true
                Task { results = await AviAPI.search(s); busy = false }
            }
        }
    }
}

struct AviLibraryView: View {
    @EnvironmentObject var m: AviModel
    @State private var seg = 0
    var body: some View {
        NavigationStack {
            VStack {
                Picker("", selection: $seg) { Text("אהובים").tag(0); Text("היסטוריה").tag(1) }
                    .pickerStyle(.segmented).padding(.horizontal, 16)
                let items = seg == 0 ? m.lib.liked : m.lib.history
                List {
                    if items.isEmpty { Text(seg == 0 ? "עוד אין שירים אהובים" : "עוד אין היסטוריה").foregroundStyle(.secondary) }
                    ForEach(items) { t in TrackRow(t: t, list: [t]) }
                }
                .listStyle(.plain)
                .safeAreaInset(edge: .bottom) { Color.clear.frame(height: m.current == nil ? 0 : 64) }
            }
            .navigationTitle("ספריה")
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var m: AviModel
    var open: () -> Void
    var body: some View {
        if let t = m.current {
            HStack(spacing: 12) {
                Button(action: open) {
                    HStack(spacing: 12) {
                        Art(t: t, size: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text(m.message ?? (m.loading ? "טוען…" : t.artist)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { m.toggle() } label: { Image(systemName: m.isPlaying ? "pause.fill" : "play.fill").font(.title2) }
                Button { m.next() } label: { Image(systemName: "forward.fill").font(.title3) }
            }
            .foregroundStyle(.primary).padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 10)
        }
    }
}

struct FullPlayer: View {
    @EnvironmentObject var m: AviModel
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var scrub: Double? = nil

    private func fmt(_ s: Double) -> String {
        let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60)
    }
    var body: some View {
        VStack(spacing: 20) {
            Capsule().fill(Color.gray.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 8)
            if let t = m.current {
                Spacer(minLength: 0)
                Art(t: t, size: 300).shadow(radius: 16, y: 8).scaleEffect(m.isPlaying ? 1 : 0.88)
                    .animation(.spring(response: 0.4), value: m.isPlaying)
                Spacer(minLength: 0)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.title).font(.system(size: 22, weight: .bold)).lineLimit(2)
                        Text(t.artist).font(.system(size: 18)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { m.toggleLike(t) } label: {
                        Image(systemName: m.isLiked(t) ? "heart.fill" : "heart").font(.title2).foregroundStyle(aviRed)
                    }
                }.padding(.horizontal, 28)
                if let msg = m.message { Text(msg).font(.callout).foregroundStyle(aviRed).padding(.horizontal, 28) }
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { scrub ?? m.position }, set: { scrub = $0 }),
                           in: 0...max(m.duration, 1)) { editing in
                        if !editing, let s = scrub { m.seek(s); scrub = nil }
                    }.tint(.gray)
                    HStack { Text(fmt(scrub ?? m.position)); Spacer(); Text(fmt(m.duration)) }
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 28).environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 44) {
                    Button { m.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 30)) }
                    Button { m.toggle() } label: {
                        Image(systemName: m.loading ? "ellipsis.circle" : (m.isPlaying ? "pause.fill" : "play.fill")).font(.system(size: 46))
                    }
                    Button { m.next() } label: { Image(systemName: "forward.fill").font(.system(size: 30)) }
                }.foregroundStyle(.primary)
                HStack(spacing: 26) { Spacer(); Button { showLyrics = true } label: { Image(systemName: "quote.bubble").font(.title3) }; Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3) } }.padding(.horizontal, 28)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showLyrics) { LyricsView() }
    }
}

struct QueueView: View {
    @EnvironmentObject var m: AviModel
    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(m.queue.enumerated()), id: \.offset) { i, t in
                    Button { m.jump(to: i) } label: {
                        HStack { Art(t: t, size: 40)
                            VStack(alignment: .leading) { Text(t.title).lineLimit(1); Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            Spacer()
                            if i == m.index { Image(systemName: "speaker.wave.2.fill").foregroundStyle(aviRed) }
                        }
                    }.buttonStyle(.plain)
                }
            }
            .listStyle(.plain).navigationTitle("הבא בתור")
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
