import SwiftUI

// G63 (user approved the mock 00:18, via main): the queue as an Apple-Music-style page over the player.
// OBSERVED from video-ab8bfd06 t=27-35 (Apple Music, iOS 26, RTL, dark cover-tinted): slide-up page, current-song
// row with star + "...", 3-4 capsule pills, "תור" section with "ניקוי", rows with left drag handles, "הוספת שירים לתור",
// "∞ הפעלה אוטומטית" section with subtitle, compact history above the current song, player controls pinned at bottom.
// User 00:18: pills are repeat, ∞ autoplay, AutoMix (NO shuffle pill). User 00:20: row art = the song's own cover (Art does that).
// Sizes/fonts measured off the 384pt-wide video (±2-3pt). Uncompiled - the builder's CI is the first compile.
// 0.5.47 round (user 07:00): the list scrolls under the pinned controls with a soft fade (was a hard dark edge, "הפס השחור"),
// bottom content margin frees the cut row ("שורה שלישית חתוכה"), and both bars respect the safe areas.

private struct AviQueueScrollKey: PreferenceKey {
    static var defaultValue: CGFloat = 1000
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// G96 (user 19:08, via main, approved mock queue-mock): 1:1 Apple Music queue - "הבא בתור" heading (no ניקוי
// button, no red delete circles; removal is a swipe), shuffle/repeat/∞ pills (the AutoMix pill is gone from the
// mock; the autoMixOn flag itself is untouched), and the controls sit in a bottom safeAreaInset so rows can never
// slide under them. That inset replaces the measured-height machinery (AviQueueControlsHKey + contentMargins).

struct QueueView: View {
    @EnvironmentObject var m: AviModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var tint = AviArtTint()
    @StateObject private var route = AviRouteName()
    @State private var showLyrics = false
    @State private var scrub: Double? = nil
    @State private var barDown = false
    @State private var currentY: CGFloat = 1000

    private func fmt(_ s: Double) -> String { let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60) }
    private var fg: Color { .white }
    private var sub: Color { Color.white.opacity(0.68) }
    private var trackCol: Color { Color.white.opacity(0.28) }

    private var historyRows: [AviTrack] {
        var h = m.lib.history
        if let c = m.current, h.first?.id == c.id { h.removeFirst() }
        return Array(h.prefix(15))
    }
    private var upcoming: [Int] { m.queue.indices.filter { $0 > m.index } }
    private var queueRows: [Int] { upcoming.filter { !m.isAutoplay(m.queue[$0]) } }
    private var autoRows: [Int] { upcoming.filter { m.isAutoplay(m.queue[$0]) } }

    var body: some View {
        GeometryReader { geo in
            // 0.5.47-fix (CI screenshot s0547-queue): the ZStack-in-VStack from the first 0.5.47 round broke the layout
            // (the List did not take the full height and the controls landed mid-screen over the rows). Back to the
            // proven 0.5.45 structure: topBar + greedy list in a plain VStack. The pinned controls ride as a bottom
            // OVERLAY instead, which never disturbs the VStack's layout, and the list's bottom content margin lets
            // every row scroll fully clear of them ("שורה שלישית חתוכה") with a soft fade ("הפס השחור").
            // G96-fix (CI s0554-queue): the safeAreaInset did NOT hold in the real build - the bar/times still
            // overlapped "הוספת שירים לתור" and the "+" sat on the bar. Frame-guaranteed instead: the controls are
            // a plain VStack child BELOW the greedy list, so the list's frame ends at the controls' top edge and no
            // row can render under them - regardless of safe-area propagation, scroll state or timing.
            VStack(spacing: 0) {
                topBar.padding(.top, geo.safeAreaInsets.top)   // the chevron clears the status bar
                list
                bottomControls(geo)
            }
        }
        .background { bg }
        .onAppear { if let t = m.current { tint.load(t) } }
        .onChange(of: m.current?.id) { _ in if let t = m.current { tint.load(t) } }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .dark)   // player is always dark with white text (G60)
        .sheet(isPresented: $showLyrics) { LyricsView().presentationDragIndicator(.visible) }
    }

    // Pinned strip: chevron closes; when the current song scrolls away it collapses into a mini row here (OBSERVED qf_32.5).
    private var topBar: some View {
        let collapsed = currentY < 40
        return ZStack {
            if collapsed, let t = m.current {
                HStack(spacing: 10) {
                    Art(t: t, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(fg).lineLimit(1)
                        Text(t.artist).font(.system(size: 13)).foregroundStyle(sub).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.padding(.trailing, 52).transition(.opacity)
            }
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).foregroundStyle(fg)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                Spacer()
            }.environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: 52).padding(.horizontal, 8)
        .animation(.easeInOut(duration: 0.2), value: collapsed)
    }

    private var currentRow: some View {
        Group {
            if let t = m.current {
                HStack(spacing: 12) {
                    Art(t: t, size: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(.system(size: 17, weight: .bold)).foregroundStyle(fg).lineLimit(1)
                        Text(t.artist).font(.system(size: 15)).foregroundStyle(sub).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button { m.toggleLike(t) } label: {
                        AviStarIcon(on: m.isLiked(t)).font(.system(size: 19, weight: .medium)).foregroundStyle(fg)
                    }
                    AviSongMenu(t: t, showExtras: true, onLyrics: { showLyrics = true }) {
                        Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(fg)
                            .frame(width: 34, height: 34).contentShape(Rectangle())
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
                .id("qCurrent")
                .background(GeometryReader { g in Color.clear.preference(key: AviQueueScrollKey.self, value: g.frame(in: .named("qscroll")).minY) })
            }
        }
    }

    private func pill<Glyph: View>(active: Bool, action: @escaping () -> Void, @ViewBuilder glyph: @escaping () -> Glyph) -> some View {
        Button(action: action) {
            glyph()
                .frame(width: 72, height: 42)
                .background(active ? tint.light : Color.white.opacity(0.12))
                .clipShape(Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }

    // G96 (approved mock): shuffle, repeat, ∞ autoplay. The AutoMix pill is REMOVED from this row per the mock
    // (the autoMixOn flag and its mixing engine stay untouched). This supersedes the 00:18 no-shuffle spec.
    private var pillsRow: some View {
        HStack(spacing: 14) {
            pill(active: m.shuffleOn, action: { m.toggleShuffle() }) {
                Image(systemName: "shuffle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(m.shuffleOn ? Color(white: 0.16) : fg)
            }
            pill(active: m.repeatMode != .off, action: { m.cycleRepeat() }) {
                Image(systemName: m.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(m.repeatMode != .off ? Color(white: 0.16) : fg)
            }
            pill(active: m.autoplayOn, action: { m.setAutoplay(!m.autoplayOn) }) {
                Image(systemName: "infinity")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(m.autoplayOn ? Color(white: 0.16) : fg)
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
    }

    private func queueRow(_ i: Int) -> some View {
        let t = m.queue[i]
        return Button { m.jump(to: i) } label: {
            HStack(spacing: 12) {
                Art(t: t, size: 44)   // user 00:20: the song's own cover
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(fg).lineLimit(1)
                    Text(t.artist).font(.system(size: 13)).foregroundStyle(sub).lineLimit(1)
                }
                Spacer(minLength: 8)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
        .swipeActions(edge: .leading, allowsFullSwipe: true) {   // G96: swipe-to-remove replaces the red circles (RTL leading = the natural swipe side)
            Button(role: .destructive) { m.removeFromQueue(at: IndexSet([i])) } label: { Label("הסרה", systemImage: "trash") }
        }
    }

    private func historyRow(_ t: AviTrack) -> some View {
        HStack(spacing: 10) {
            Art(t: t, size: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(t.title).font(.system(size: 14, weight: .medium)).foregroundStyle(fg.opacity(0.85)).lineLimit(1)
                Text(t.artist).font(.system(size: 12)).foregroundStyle(sub).lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }

    // G96 (approved mock): "הבא בתור", and the ניקוי button is GONE (removal is a per-row swipe). When autoplay
    // is on, a small gray note under the heading says so, like the mock's "השמעה אוטומטית פעילה".
    private var queueHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("הבא בתור").font(.system(size: 22, weight: .bold)).foregroundStyle(fg)
            if m.autoplayOn {
                Text("השמעה אוטומטית פעילה").font(.system(size: 13)).foregroundStyle(sub)
            }
        }
        .padding(.top, 8).textCase(nil)
    }

    private var autoplayHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: "infinity").font(.system(size: 17, weight: .bold))
                Text("השמעה אוטומטית").font(.system(size: 20, weight: .bold))   // G96: the mock's heading (was "הפעלה אוטומטית")
            }.foregroundStyle(fg)
            Text("מוזיקה דומה תמשיך להיות מופעלת").font(.system(size: 13)).foregroundStyle(sub)
        }
        .padding(.top, 14).textCase(nil)
    }

    private var addRow: some View {
        Button {
            dismiss()
            NotificationCenter.default.post(name: .aviOpenSearch, object: nil)
        } label: {
            HStack(spacing: 12) {
                Text("הוספת שירים לתור").font(.system(size: 17, weight: .medium)).foregroundStyle(fg)
                Spacer()
                ZStack {
                    Circle().fill(tint.light).frame(width: 30, height: 30)
                    Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(white: 0.16))
                }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                if !historyRows.isEmpty {
                    Section {
                        ForEach(Array(historyRows.enumerated()), id: \.offset) { _, t in historyRow(t) }
                            .moveDisabled(true).deleteDisabled(true)
                    }
                }
                Section {
                    currentRow.moveDisabled(true).deleteDisabled(true)
                    pillsRow.moveDisabled(true).deleteDisabled(true)
                }
                if !queueRows.isEmpty {
                    Section(header: queueHeader) {
                        // G96 (approved mock): NO permanent red delete circles - the drag handles stay always-on,
                        // removal is a destructive SWIPE on the row itself.
                        ForEach(queueRows, id: \.self) { i in queueRow(i) }
                            .onMove { from, to in moveRows(from: from, to: to, map: queueRows) }
                            .deleteDisabled(true)
                    }
                }
                Section { addRow.moveDisabled(true).deleteDisabled(true) }
                if m.autoplayOn && !autoRows.isEmpty {
                    Section(header: autoplayHeader) {
                        ForEach(autoRows, id: \.self) { i in queueRow(i) }
                            .onMove { from, to in moveRows(from: from, to: to, map: autoRows) }
                            .deleteDisabled(true)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))   // drag handles always visible, like Apple (G45)
            .coordinateSpace(name: "qscroll")
            .onPreferenceChange(AviQueueScrollKey.self) { currentY = $0 }
            .onAppear { proxy.scrollTo("qCurrent", anchor: .top) }   // ESTIMATE: lands the current row at the top; history waits above
        }
    }

    private func moveRows(from: IndexSet, to: Int, map: [Int]) {
        let queueFrom = IndexSet(from.map { map[$0] })
        let dest = to < map.count ? map[to] : ((map.last ?? m.index) + 1)
        m.moveQueue(from: queueFrom, to: dest)
    }

    private func bottomControls(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                AviThinBar(value: (scrub ?? m.position) / max(m.duration, 1), fill: fg, track: trackCol,
                           onScrub: { scrub = $0 * max(m.duration, 1) },
                           onCommit: { m.seek($0 * max(m.duration, 1)); scrub = nil }, isDragging: $barDown)
                HStack { Text(fmt(scrub ?? m.position)); Spacer(); Text("-" + fmt(max(0, m.duration - (scrub ?? m.position)))) }
                    .font(.system(size: 12, weight: barDown ? .bold : .medium)).foregroundStyle(barDown ? Color.white : sub)
            }.padding(.horizontal, geo.size.width * 0.062).environment(\.layoutDirection, .leftToRight)
            Spacer().frame(height: 16)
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
            Spacer().frame(height: 20)
            AviVolumeBar().padding(.horizontal, geo.size.width * 0.062).foregroundStyle(sub)
            Spacer().frame(height: 16)
            HStack(alignment: .top) {
                Button { showLyrics = true } label: { Image(systemName: "quote.bubble").font(.system(size: 20)).frame(maxWidth: .infinity) }
                VStack(spacing: 4) {
                    AviRoutePicker().frame(width: 28, height: 28)
                    if !route.name.isEmpty { Text(route.name).font(.system(size: 11)).lineLimit(1) }
                }.frame(maxWidth: .infinity)
                Button { dismiss() } label: {
                    Image(systemName: "list.bullet").font(.system(size: 20))
                        .frame(width: 44, height: 34).background(Color.white.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }.frame(maxWidth: .infinity)
            }.padding(.horizontal, geo.size.width * 0.06).foregroundStyle(Color.white).environment(\.layoutDirection, .leftToRight)
            Spacer().frame(height: 10)   // 0.5.48-fix: FIXED height - a flexible Spacer let the overlay take the full screen height and scattered the controls (builder's diagnosis, CI screenshot s0548-queue)
        }
        .fixedSize(horizontal: false, vertical: true)   // the VStack child pins this block at its ideal height
        .padding(.bottom, geo.safeAreaInsets.bottom)   // G67/G96-fix: the controls clear the home indicator (the safeAreaInset round dropped this)
        // G96: no black fade and no measured-height reporting - nothing scrolls under the controls any more, and
        // the page's continuous cover-tint background shows through behind them (the mock has no black strip).
    }

    private var bg: some View {   // same blurred-cover treatment as the player (G57/G60)
        ZStack {
            LinearGradient(colors: [tint.color.opacity(0.75), Color(red: 0.07, green: 0.05, blue: 0.05)], startPoint: .top, endPoint: .bottom)
            Color.clear.overlay {
                AsyncImage(url: m.current?.thumb) { ph in
                    switch ph {
                    case .success(let i): i.resizable().aspectRatio(contentMode: .fill).scaleEffect(1.7).blur(radius: 60).saturation(1.25)
                    default: Color.clear
                    }
                }.id(m.current?.thumb).transition(.opacity)
            }.clipped()
            // G96 (approved mock): a CONTINUOUS cover tint top-to-bottom - softened so it never reads as full black.
            Color.black.opacity(0.30)
            LinearGradient(colors: [.clear, tint.color.opacity(0.30)], startPoint: .center, endPoint: .bottom)
        }.ignoresSafeArea()
    }
}
