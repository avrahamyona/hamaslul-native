import SwiftUI

// G40: full player v3 (user approved preview-player3-dark/light.png, 17:24 "תוציא את זה"). REPLACES the whole file (base d1376c0, = G30+G38).
// Layout proportions measured from Apple Music sheet #35 frame 0:01 and scaled to the screen height (844pt reference): ESTIMATES.
// Changes vs G30/G38: art 88% width with 8pt radius, "..." and star plain (no circles), thin 3pt progress bar, three bottom icons
// (lyrics, route with device name, queue), sleep timer moved into the "..." menu. Playback code untouched. Uncompiled.

// G66 (user approved 07:00, via main): open/close now matches Apple Music exactly (OBSERVED video-eab16557, 15 fps):
// the WHOLE page slides up over the static home with its contents at final size from the first frame (no zoom, no fade,
// no art morph; ≈0.2-0.3 s), and closes with the same slide down. That is the native fullScreenCover animation, so the
// G61 zoom layer (appeared / scaleEffect 0.12 / opacity / mini-art anchor / AviZoomBridge) is DELETED entirely.
// The swipe-to-close is now an interactive drag that follows the finger (same upper-60% start zone as G59b); on release,
// 120pt+ or a fling dismisses (the cover slides down from the current offset - ESTIMATE: SwiftUI animates the removal
// from the view's current animated state), otherwise it springs back. Uncompiled - the builder's CI is the first compile.

// G60: Apple-style bar (OBSERVED in ab8bfd06): thin translucent capsule, no thumb; while touched it grows ~2.6x and the fill turns pure white.
// Touch is relative: dragging moves from the current position, a plain tap does not seek. Heights are ESTIMATES (idle 5pt, touched 13pt).
struct AviThinBar: View {
    var value: Double                 // 0...1
    var fill: Color
    var track: Color
    var onScrub: (Double) -> Void
    var onCommit: (Double) -> Void
    var isDragging: Binding<Bool>? = nil
    @State private var dragging = false
    @State private var start: Double? = nil
    var body: some View {
        GeometryReader { g in
            let h: CGFloat = dragging ? 13 : 5
            ZStack(alignment: .leading) {
                Capsule().fill(track).frame(height: h)
                Capsule().fill(fill.opacity(dragging ? 1 : 0.75)).frame(width: max(0, min(1, value)) * g.size.width, height: h)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if start == nil { start = value; dragging = true; isDragging?.wrappedValue = true }
                    if abs(v.translation.width) > 2 { onScrub(max(0, min(1, (start ?? value) + v.translation.width / max(g.size.width, 1)))) }
                }
                .onEnded { v in
                    if abs(v.translation.width) > 2 { onCommit(max(0, min(1, (start ?? value) + v.translation.width / max(g.size.width, 1)))) }
                    start = nil; dragging = false; isDragging?.wrappedValue = false
                })
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: dragging)
        }.frame(height: 30)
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
    // G94: no local dest - "מעבר לאומן/לאלבום" posts .aviOpenDest and the ROOT presents the page.
    @State private var artistPop = UserDefaults.standard.string(forKey: "aviShot") == "playerpop"   // CI screenshot only
    @State private var albumSub: String? = nil
    @Environment(\.dismiss) private var dismissPlayer
    @State private var dragY: CGFloat = 0        // G66: interactive close drag follows the finger

    private func fmt(_ s: Double) -> String { let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60) }
    // G60: the player is always dark with white text (user 23:54); the cover blur gets a dark overlay so white stays readable on light covers.
    private var dark: Bool { true }
    private var fg: Color { .white }
    private var sub: Color { Color.white.opacity(0.68) }
    private var track: Color { Color.white.opacity(0.28) }
    @State private var barDown = false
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
                // G98 (user 19:11, via main): the top drag handle rendered too long on device. Split into an
                // explicit 36x5 grabber (Apple Music's size) over a separate full-width invisible hit strip, so no
                // modifier chain can stretch the visible bar again. G59/G66: the wide strip is the tap/drag target.
                Color.clear.frame(maxWidth: .infinity).frame(height: 26).padding(.bottom, 10)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissPlayer() }
                    .overlay(alignment: .top) {
                        Capsule().fill(sub.opacity(0.6)).frame(width: 36, height: 5).padding(.top, 8).allowsHitTesting(false)
                    }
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
                    // G61 (OBSERVED s_p1 6-9,11-12): paused shrinks to ~0.75; playing grows back with a slight overshoot; the shadow shrinks with it.
                    .shadow(color: .black.opacity(m.isPlaying ? 0.35 : 0.18), radius: m.isPlaying ? 18 : 8, y: m.isPlaying ? 10 : 4)
                    .scaleEffect(m.isPlaying && !reduceMotion ? 1 : 0.75)
                    .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.6), value: m.isPlaying)
                    .id(t.id).transition(.opacity)   // G61: crossfade on song change (animation on the container below)

                    Spacer().frame(height: 38 * s)
                    HStack(alignment: .center, spacing: 18) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.system(size: 20, weight: .bold)).foregroundStyle(fg).lineLimit(1).id("ttl-\(t.id)").transition(.opacity)
                            // G89 (user 17:44, via main, video): tap-opened popups use Apple Music's menu animation -
                            // a quick spring that grows the card out of the tapped element, not a plain ease-out.
                            Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { artistPop.toggle() } } label: {
                                Text(t.artist).font(.system(size: 17)).foregroundStyle(sub).lineLimit(1).id("art-\(t.id)").transition(.opacity)   // G61: crossfade on song change
                            }.buttonStyle(.plain)
                        }
                        Spacer(minLength: 8)
                        Button { m.toggleLike(t) } label: {
                            AviStarIcon(on: m.isLiked(t)).font(.system(size: 19, weight: .medium)).foregroundStyle(fg)
                        }
                        AviSongMenu(t: t, showExtras: true, onLyrics: { showLyrics = true }) {
                            Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundStyle(fg)
                                .frame(width: 30, height: 30).overlay(Circle().stroke(Color.white, lineWidth: 1.8))   // G57 ring (v4)
                        }
                    }.padding(.horizontal, geo.size.width * 0.062)
                    .overlay(alignment: .topLeading) {     // opens UPWARD above the title row, never over the transport controls (user 19:43)
                        if artistPop, let t = m.current {
                            // G60 (OBSERVED in Apple frame 1d43f7ad ~9.4 s): glass card ~249x139pt, radius ~30, two rows, no divider; icon on the right, title 17pt white,
                            // subtitle 13pt translucent (album row "Single - <name>", artist row = artist name). Still opens upward (user 22:43).
                            VStack(spacing: 14) {
                                // G94 (user 19:07, via main): no window-in-window - ask the ROOT to close the
                                // player and open the album page (same for the artist below).
                                Button { artistPop = false; Task { if let a = await AviNav.album(for: t) { NotificationCenter.default.post(name: .aviOpenDest, object: AviDest.album(a)) } else { m.flash("לא נמצא אלבום מדויק לשיר") } } } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: "square.stack").font(.system(size: 22)).frame(width: 30)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("מעבר לאלבום").font(.system(size: 17))
                                            Text(albumSub ?? " ").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Button { artistPop = false; Task { if let a = await AviNav.artist(for: t) { NotificationCenter.default.post(name: .aviOpenDest, object: AviDest.artist(a)) } else { m.flash("לא נמצא אומן מדויק") } } } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: "music.mic").font(.system(size: 22)).frame(width: 30)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("מעבר לאומן").font(.system(size: 17))
                                            Text(t.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                            .padding(.horizontal, 20).padding(.vertical, 18)
                            .foregroundStyle(Color.white).frame(width: 249)
                            .aviGlass(cornerRadius: 30)
                            .offset(x: geo.size.width * 0.062, y: -145)
                            .task(id: t.id) {   // album name + type for the subtitle
                                albumSub = nil
                                if let a = await AviNav.album(for: t) {
                                    let k = a.kind.lowercased()
                                    albumSub = (k == "single" ? "Single - " : (k == "ep" ? "EP - " : "")) + a.title
                                }
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.7, anchor: .bottomLeading)))   // G89: grows from the artist name (ESTIMATE of Apple's spring scale)
                        }
                    }
                    if let msg = m.message, !msg.hasPrefix("טוען") { Text(msg).font(.callout).foregroundStyle(aviRed).padding(.horizontal, 28).padding(.top, 4) }

                    Spacer().frame(height: 30 * s)
                    VStack(spacing: 4) {
                        AviThinBar(value: (scrub ?? m.position) / max(m.duration, 1), fill: fg, track: track,
                                   onScrub: { scrub = $0 * max(m.duration, 1) },
                                   onCommit: { m.seek($0 * max(m.duration, 1)); scrub = nil }, isDragging: $barDown)
                        HStack { Text(fmt(scrub ?? m.position)); Spacer(); Spacer(); Text("-" + fmt(max(0, m.duration - (scrub ?? m.position)))) }
                            .font(.system(size: 12, weight: barDown ? .bold : .medium)).foregroundStyle(barDown ? Color.white : sub)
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
                    }.padding(.horizontal, geo.size.width * 0.06).foregroundStyle(Color.white).environment(\.layoutDirection, .leftToRight)   // G60: white
                    Spacer(minLength: 8)
                }
            }.frame(maxWidth: .infinity)
            // G61: song change crossfades cover/title/artist (their .id changes). G66: no open/close zoom - the cover slide is the whole animation.
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: m.current?.id)
            .contentShape(Rectangle())
            // G66: interactive close drag. Tracks the finger when it STARTS in the upper ~60% (G59b's zone, so the scrubber,
            // transport, volume and bottom icons never trigger it; child gestures there win anyway). Release past 120pt or
            // with a fling dismisses; otherwise the page springs back to 0.
            .gesture(DragGesture(minimumDistance: 10)
                .onChanged { v in
                    guard v.startLocation.y < geo.size.height * 0.60 else { return }
                    dragY = max(0, v.translation.height)
                }
                .onEnded { v in
                    guard v.startLocation.y < geo.size.height * 0.60 else { dragY = 0; return }
                    if v.translation.height > 120 || v.predictedEndTranslation.height > 400 {   // ESTIMATE thresholds
                        dismissPlayer()   // the cover slides down from the current offset (ESTIMATE: continuity)
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragY = 0 }
                    }
                })
        }
        .contentShape(Rectangle()).onTapGesture { if artistPop { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { artistPop = false } } }   // G89: same spring on close
        .background {   // G57: blurred cover colours (v4), the old flat wash stays underneath as fallback
            ZStack {
                wash.animation(.easeInOut(duration: 0.6), value: tint.color.description)
                Color.clear.overlay {
                    AsyncImage(url: m.current?.thumb) { ph in
                        switch ph { case .success(let i): i.resizable().aspectRatio(contentMode: .fill).scaleEffect(1.7).blur(radius: 60).saturation(1.25); default: Color.clear }
                    }.id(m.current?.thumb).transition(.opacity)   // G61: blurred background crossfades with the song
                }.clipped()
                Color.black.opacity(0.40)
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom)
            }.ignoresSafeArea().animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: m.current?.id)   // G61
        }
        .offset(y: dragY)   // G66: the whole page moves with the finger, background included
        .onAppear { if let t = m.current { tint.load(t) } }
        .onChange(of: m.current?.id) { _ in if let t = m.current { withAnimation(.easeInOut(duration: 0.3)) { tint.load(t) } } }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .dark)   // G60: always dark, white text
        .fullScreenCover(isPresented: $showQueue) { QueueView() }   // G63: the queue is a page over the player (Apple, OBSERVED ab8bfd06), not a sheet
        .sheet(isPresented: $showLyrics) { LyricsView().presentationDragIndicator(.visible) }
    }
}
