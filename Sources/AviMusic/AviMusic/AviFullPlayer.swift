import SwiftUI

// G40: full player v3 (user approved preview-player3-dark/light.png, 17:24 "תוציא את זה"). REPLACES the whole file (base d1376c0, = G30+G38).
// Layout proportions measured from Apple Music sheet #35 frame 0:01 and scaled to the screen height (844pt reference): ESTIMATES.
// Changes vs G30/G38: art 88% width with 8pt radius, "..." and star plain (no circles), thin 3pt progress bar, three bottom icons
// (lyrics, route with device name, queue), sleep timer moved into the "..." menu. Playback code untouched. Uncompiled.

private struct AviThinBar: View {
    var value: Double                 // 0...1
    var fill: Color
    var track: Color
    var onScrub: (Double) -> Void
    var onCommit: (Double) -> Void
    @State private var dragging = false
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track).frame(height: dragging ? 8 : 4)
                Capsule().fill(fill).frame(width: max(0, min(1, value)) * g.size.width, height: dragging ? 8 : 4)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in dragging = true; onScrub(max(0, min(1, v.location.x / g.size.width))) }
                .onEnded { v in dragging = false; onCommit(max(0, min(1, v.location.x / g.size.width))) })
            .animation(.easeOut(duration: 0.15), value: dragging)
        }.frame(height: 22)
    }
}

struct FullPlayer: View {
    @EnvironmentObject var m: AviModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var tint = AviArtTint()
    @StateObject private var route = AviRouteName()
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var scrub: Double? = nil
    @State private var dest: AviDest? = nil

    private func fmt(_ s: Double) -> String { let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60) }
    private var dark: Bool { scheme == .dark }
    private var fg: Color { dark ? .white : Color(white: 0.11) }
    private var sub: Color { dark ? Color.white.opacity(0.65) : Color.black.opacity(0.55) }
    private var track: Color { dark ? Color.white.opacity(0.25) : Color.black.opacity(0.15) }
    private var wash: LinearGradient {
        let top = dark ? tint.color.opacity(0.75) : tint.color.opacity(0.28)
        let bottom: Color = dark ? Color(red: 0.07, green: 0.05, blue: 0.05) : Color(red: 0.99, green: 0.95, blue: 0.93)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        GeometryReader { geo in
            let s = min(1.1, max(0.82, geo.size.height / 844))     // vertical scale vs the 844pt reference
            let side = geo.size.width * 0.876
            VStack(spacing: 0) {
                Capsule().fill(sub.opacity(0.6)).frame(width: 36, height: 5).padding(.top, 8)
                if let t = m.current {
                    Spacer().frame(height: 30 * s)
                    ZStack {
                        AsyncImage(url: t.thumb) { ph in
                            switch ph {
                            case .success(let i): i.resizable().aspectRatio(contentMode: .fill).scaleEffect(4.0 / 3.0)   // cuts the black bars of hqdefault
                            default: Color(.secondarySystemFill)
                            }
                        }
                    }
                    .frame(width: side, height: side).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                    .scaleEffect(m.isPlaying && !reduceMotion ? 1 : 0.92).animation(.spring(response: 0.4), value: m.isPlaying)
                    .id(t.id).transition(.opacity)

                    Spacer().frame(height: 38 * s)
                    HStack(alignment: .center, spacing: 18) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.system(size: 20, weight: .bold)).foregroundStyle(fg).lineLimit(1).id("ttl-\(t.id)").transition(.opacity)
                            Menu {
                            Button { Task { if let a = await AviNav.album(for: t) { dest = .album(a) } else { m.flash("לא נמצא אלבום מדויק לשיר") } } } label: { Label("מעבר לאלבום", systemImage: "square.stack") }
                            Button { Task { if let a = await AviNav.artist(for: t) { dest = .artist(a) } else { m.flash("לא נמצא אומן מדויק") } } } label: { Label("מעבר לאומן", systemImage: "music.mic") }
                            } label: { Text(t.artist).font(.system(size: 17)).foregroundStyle(sub).lineLimit(1) }
                        }
                        Spacer(minLength: 8)
                        Button { m.toggleLike(t) } label: {
                            AviStarIcon(on: m.isLiked(t)).font(.system(size: 19, weight: .medium)).foregroundStyle(fg)
                        }
                        Menu {
                            Button { m.toggleLike(t) } label: { Label(m.isLiked(t) ? "הסר מהספריה" : "הוסף לספריה", systemImage: m.isLiked(t) ? "minus.circle" : "plus") }
                            Menu {
                                ForEach(m.lib.playlists) { p in Button(p.name) { m.add(t, toPlaylist: p.id) } }
                            } label: { Label("הוסף לפלייליסט", systemImage: "music.note.list") }
                            Button { m.playNext(t) } label: { Label("נגן הבא", systemImage: "text.insert") }
                            Button { m.addToEnd(t) } label: { Label("הוסף לסוף התור", systemImage: "text.badge.plus") }
                            Button { m.station(from: t); m.flash("מתחילה תחנה מהשיר") } label: { Label("יצירת תחנה", systemImage: "dot.radiowaves.left.and.right") }
                            Button { showLyrics = true } label: { Label("מילים", systemImage: "quote.bubble") }
                            ShareLink(item: URL(string: "https://music.youtube.com/watch?v=\(t.id)")!, subject: Text(t.title), message: Text("\(t.title) · \(t.artist)")) { Label("שיתוף שיר", systemImage: "square.and.arrow.up") }
                            Menu {
                                ForEach([15, 30, 60], id: \.self) { mins in Button("\(mins) דקות") { m.setSleep(minutes: mins) } }
                                if m.sleepAt != nil { Button("בטל טיימר", role: .destructive) { m.setSleep(minutes: nil) } }
                            } label: { Label("טיימר שינה", systemImage: m.sleepAt == nil ? "moon" : "moon.fill") }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 19, weight: .bold)).foregroundStyle(fg) }
                    }.padding(.horizontal, geo.size.width * 0.062)
                    if let msg = m.message { Text(msg).font(.callout).foregroundStyle(aviRed).padding(.horizontal, 28).padding(.top, 4) }

                    Spacer().frame(height: 30 * s)
                    VStack(spacing: 4) {
                        AviThinBar(value: (scrub ?? m.position) / max(m.duration, 1), fill: fg, track: track,
                                   onScrub: { scrub = $0 * max(m.duration, 1) },
                                   onCommit: { m.seek($0 * max(m.duration, 1)); scrub = nil })
                        HStack { Text(fmt(scrub ?? m.position)); Spacer(); Text("-" + fmt(max(0, m.duration - (scrub ?? m.position)))) }
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(sub)
                    }.padding(.horizontal, geo.size.width * 0.062).environment(\.layoutDirection, .leftToRight)

                    Spacer().frame(height: 30 * s)
                    HStack {
                        AviHoldSeek(direction: -1, image: "backward.fill").font(.system(size: 32))
                        Spacer()
                        Button { m.toggle() } label: {
                            Image(systemName: m.loading ? "ellipsis" : (m.isPlaying ? "pause.fill" : "play.fill")).font(.system(size: 42))
                                .contentTransition(.symbolEffect(.replace))
                        }.buttonStyle(AviPressStyle(scale: 0.9))
                        Spacer()
                        AviHoldSeek(direction: 1, image: "forward.fill").font(.system(size: 32))
                    }.padding(.horizontal, geo.size.width * 0.19).foregroundStyle(fg).environment(\.layoutDirection, .leftToRight)

                    Spacer().frame(height: 58 * s)
                    AviVolumeBar().padding(.horizontal, geo.size.width * 0.062).foregroundStyle(sub)

                    Spacer().frame(height: 26 * s)
                    HStack(alignment: .top) {
                        Button { showLyrics = true } label: { Image(systemName: "quote.bubble").font(.system(size: 20)).frame(maxWidth: .infinity) }
                        VStack(spacing: 4) {
                            AviRoutePicker().frame(width: 28, height: 28)
                            if !route.name.isEmpty { Text(route.name).font(.system(size: 11)).lineLimit(1) }
                        }.frame(maxWidth: .infinity)
                        Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.system(size: 20)).frame(maxWidth: .infinity) }
                    }.padding(.horizontal, geo.size.width * 0.06).foregroundStyle(sub).environment(\.layoutDirection, .leftToRight)
                    Spacer(minLength: 8)
                }
            }.frame(maxWidth: .infinity)
        }
        .background(wash.ignoresSafeArea().animation(.easeInOut(duration: 0.6), value: tint.color.description))
        .onAppear { if let t = m.current { tint.load(t) } }
        .onChange(of: m.current?.id) { _ in if let t = m.current { withAnimation(.easeInOut(duration: 0.3)) { tint.load(t) } } }
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $showQueue) { QueueView().presentationDragIndicator(.visible) }
        .sheet(isPresented: $showLyrics) { LyricsView().presentationDragIndicator(.visible) }
        .sheet(item: $dest) { AviDestSheet(d: $0) }
    }
}
