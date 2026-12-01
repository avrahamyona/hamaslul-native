import SwiftUI

// G30: FullPlayer redesigned 1:1 after Apple Music #35 0:01-0:10 (user-approved mocks preview-player-dark/light.png).
// REPLACES `struct FullPlayer` in AviViews.swift (delete the old one). All behavior is kept:
// hold-seek, sleep timer, lyrics, queue, route picker, go-to album/artist, message line.
// Star replaces the heart (user decision 13:43: star, as in Apple Music). Light/dark follows the system.
// Uncompiled. Layout numbers are ESTIMATES read from the mock, not measured from Apple.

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

    private func fmt(_ s: Double) -> String {
        let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60)
    }
    private var dark: Bool { scheme == .dark }
    private var fg: Color { dark ? .white : Color(white: 0.11) }
    private var sub: Color { dark ? Color.white.opacity(0.65) : Color.black.opacity(0.55) }
    private var wash: LinearGradient {
        let top = dark ? tint.color.opacity(0.75) : tint.color.opacity(0.28)
        let bottom: Color = dark ? Color(red: 0.07, green: 0.05, blue: 0.05) : Color(red: 0.99, green: 0.95, blue: 0.93)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
    private func pill(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .bold)).foregroundStyle(fg)
            .frame(width: 34, height: 34).background(Circle().fill(dark ? Color.white.opacity(0.18) : Color.black.opacity(0.08)))
    }
    var body: some View {
        VStack(spacing: 18) {
            Capsule().fill(sub.opacity(0.6)).frame(width: 40, height: 5).padding(.top, 8)
            if let t = m.current {
                Spacer(minLength: 0)
                Art(t: t, size: 320).shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                    .scaleEffect(m.isPlaying && !reduceMotion ? 1 : 0.9).animation(.spring(response: 0.4), value: m.isPlaying)
                    .id("art-\(t.id)").transition(.opacity)
                Spacer(minLength: 0)
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t.title).font(.system(size: 22, weight: .bold)).foregroundStyle(fg).lineLimit(2).id("ttl-\(t.id)").transition(.opacity)
                        Text(t.artist).font(.system(size: 18)).foregroundStyle(sub).lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        Button { m.toggleLike(t) } label: { AviStarIcon(on: m.isLiked(t)).font(.system(size: 15, weight: .bold)).foregroundStyle(fg).frame(width: 34, height: 34).background(Circle().fill(dark ? Color.white.opacity(0.18) : Color.black.opacity(0.08))) }
                        Menu {
                            Button { Task { if let a = await AviNav.album(for: t) { dest = .album(a) } else { m.flash("לא נמצא אלבום מדויק לשיר") } } } label: { Label("מעבר לאלבום", systemImage: "square.stack") }
                            Button { Task { if let a = await AviNav.artist(for: t) { dest = .artist(a) } else { m.flash("לא נמצא אומן מדויק") } } } label: { Label("מעבר לאומן", systemImage: "music.mic") }
                        } label: { pill("ellipsis") }
                    }
                }.padding(.horizontal, 28)
                if let msg = m.message { Text(msg).font(.callout).foregroundStyle(aviRed).padding(.horizontal, 28) }
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { scrub ?? m.position }, set: { scrub = $0 }),
                           in: 0...max(m.duration, 1)) { editing in
                        if !editing, let s = scrub { m.seek(s); scrub = nil }
                    }.tint(fg)
                    HStack { Text(fmt(scrub ?? m.position)); Spacer(); Text("-" + fmt(max(0, m.duration - (scrub ?? m.position)))) }
                        .font(.caption).foregroundStyle(sub)
                }.padding(.horizontal, 28).environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 56) {
                    AviHoldSeek(direction: -1, image: "backward.fill")
                    Button { m.toggle() } label: {
                        Image(systemName: m.loading ? "ellipsis" : (m.isPlaying ? "pause.fill" : "play.fill")).font(.system(size: 50)).contentTransition(.symbolEffect(.replace))
                    }.buttonStyle(AviPressStyle(scale: 0.9))
                    AviHoldSeek(direction: 1, image: "forward.fill")
                }.foregroundStyle(fg).environment(\.layoutDirection, .leftToRight)
                AviVolumeBar().padding(.horizontal, 28).foregroundStyle(sub)
                HStack(spacing: 0) {
                    Menu {
                        ForEach([15, 30, 60], id: \.self) { mins in Button("\(mins) דקות") { m.setSleep(minutes: mins) } }
                        if m.sleepAt != nil { Button("בטל טיימר", role: .destructive) { m.setSleep(minutes: nil) } }
                    } label: { Image(systemName: m.sleepAt == nil ? "moon" : "moon.fill").font(.title3).frame(maxWidth: .infinity) }
                    Button { showLyrics = true } label: { Image(systemName: "quote.bubble").font(.title3).frame(maxWidth: .infinity) }
                    VStack(spacing: 2) { AviRoutePicker().frame(width: 28, height: 28)
                        if !route.name.isEmpty { Text(route.name).font(.system(size: 10)).lineLimit(1) } }.frame(maxWidth: .infinity)
                    Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3).frame(maxWidth: .infinity) }
                }.padding(.horizontal, 28).foregroundStyle(sub)
                Spacer(minLength: 8)
            }
        }
        .background(wash.ignoresSafeArea())
        .onAppear { if let t = m.current { tint.load(t) } }
        .onChange(of: m.current?.id) { _ in if let t = m.current { withAnimation(.easeInOut(duration: 0.3)) { tint.load(t) } } }
        .animation(.easeInOut(duration: 0.6), value: tint.color.description)
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $showQueue) { QueueView().presentationDragIndicator(.visible) }
        .sheet(isPresented: $showLyrics) { LyricsView().presentationDragIndicator(.visible) }
        .sheet(item: $dest) { AviDestSheet(d: $0) }
    }
}
