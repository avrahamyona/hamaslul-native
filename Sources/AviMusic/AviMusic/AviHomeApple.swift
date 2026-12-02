import SwiftUI

// G32: Apple-Music-style home (mock preview-home-dark/light.png, ref #20/#41). Uncompiled.
// Replaces the body of AviHome (AviViews.swift). Uses existing Art, TrackRow, AviVibesSection, aviDestinations.
// Honesty: Apple's editorial cards have no source here; the big card is built from the user's own history.

struct AviHomeHeroCard: View {
    let tracks: [AviTrack]
    @EnvironmentObject var m: AviModel
    var body: some View {
        Button { if let f = tracks.first { m.play(f) } } label: {
            ZStack(alignment: .bottomLeading) {
                if let t = tracks.first {
                    Art(t: t, size: 340, drift: true).frame(maxWidth: .infinity).frame(height: 340).clipped().blur(radius: 0)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text("המושמעים ביותר שלך").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    Text(tracks.prefix(2).map { $0.artist }.joined(separator: " ו")).font(.system(size: 24, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                }.padding(16)
            }
            .frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.aviPress).padding(.horizontal, 20).aviFadeIn()
    }
}

struct AviShelfHeader: View {
    let title: String
    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 22, weight: .bold))
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary)
            Spacer()
        }.padding(.horizontal, 20)
    }
}

// G97: mm:ss for the resume banner.
private func fmtResume(_ s: Double) -> String { let t = Int(max(0, s)); return String(format: "%d:%02d", t / 60, t % 60) }

struct AviHomeApple: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    @Namespace private var zoomNS   // G61: card-to-page zoom for every card in this stack (via .aviZoomNS)
    var onExit: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    AviScrollProbe()
                    // G61 (OBSERVED s_e3 7-9): no in-scroll title - the bar's LARGE title collapses to a small one on scroll.
                    Spacer().frame(height: 0)
                    // G97 (user 19:10, via main): after leaving the app the last song was restored but had NO way to
                    // continue it. An explicit resume banner at the top of home until any play starts (AviModel clears
                    // the flag). Resumes from the exact saved second (the saved position already sits in the player).
                    if m.resumedFromColdStart, let t = m.current, !m.isPlaying {
                        Button { m.toggle() } label: {
                            HStack(spacing: 12) {
                                Art(t: t, size: 48)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("ממשיכים מאיפה שהפסקת").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                                    Text(t.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                    Text(t.artist + " · " + fmtResume(m.position)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "play.fill").font(.system(size: 20)).foregroundStyle(.white)
                                    .frame(width: 44, height: 44).background(Circle().fill(aviRed))
                            }.padding(10)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemBackground)))
                        }.buttonStyle(.aviPress).padding(.horizontal, 16).aviFadeIn()
                    }
                    AviHomeShelves(row: .topPicks)            // row 1: בחירות מובילות עבורך
                        .padding(.top, -16)   // G77 (user 17:32): shrink the gap under the large "עמוד הבית" title (ESTIMATE 16pt; CI screenshot decides)
                    if !m.lib.history.isEmpty {                // row 2: הושמעו לאחרונה (unchanged)
                        AviShelfHeader(title: "הושמעו לאחרונה").aviFadeIn()
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(m.lib.history.prefix(20)) { t in
                                    Button { m.play(t) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Art(t: t, size: 140, drift: true).frame(width: 140, height: 140).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            Text(t.title).font(.system(size: 14)).lineLimit(1).frame(width: 140, alignment: .leading)
                                            Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).frame(width: 140, alignment: .leading)
                                        }
                                    }.buttonStyle(.aviPress)
                                }
                            }.padding(.horizontal, 20).scrollTargetLayout()
                        }.scrollTargetBehavior(.viewAligned).aviFadeIn()
                    }
                    AviFavArtistsRow()                                    // P3: אמנים מועדפים (moved up, as in the mock)
                    AviByArtistRow()                                      // P3: שירים לפי אמנים
                    AviByAlbumRow()                                       // P3: שירים לפי אלבומים
                    AviMoreLikeRow(slot: 0)                               // row 3: עוד כמו (hidden until he opens albums)
                    AviHomeShelves(row: .forYou)                          // row 4: פלייליסטים במיוחד עבורך
                    AviMoreLikeRow(slot: 1)                               // row 5: a second, different "עוד כמו"
                    AviHomeShelves(row: .stations)                        // row 6: תחנות בשבילך
                    AviHomeShelves(row: .moods)                           // row 7: אווירה
                    AviNewItemsRow()                                      // row 8: חדש
                    AviFansRow(slot: 0)                                   // row 9: מעריצי X אוהבים גם
                    AviFansRow(slot: 1)                                   // row 11: a second one
                    AviReplayRow()                                        // row 12: הפעלה חוזרת (approximation)
                    AviMoreFromRow()                                      // row 13: עוד מהאמנים שלך
                    AviRecommendedRow(index: 0)                           // G80+G81: מעריצי X אוהבים (slot-frozen)
                    AviRecommendedRow(index: 1)                           // G80+G81: a second seed artist
                    AviPopularRow()                                       // G86: פופולרי - 10 IL trends (slot-frozen)
                    AviItemRow(title: "חדש ופופולרי בישראל", items: AviQueryRows.trending)   // row 14 (approximation)
                    AviItemRow(title: "פלייליסטים לפי סגנון", items: AviQueryRows.genres)    // row 15 (approximation)
                    AviItemRow(title: "לפי מצב הרוח עכשיו", items: AviQueryRows.byHour, keepOrder: true)   // row 16, the home's last row (G72 item 2: the page ends here)
                }
                .padding(.bottom, 190)
            }
            .aviTracksScroll(chrome)
            .onAppear {
                AviAutoStar.shared.model = m; AviAutoStar.shared.check()
                AviHomeFreezeStore.shared.refreshIfNeeded(liked: m.lib.liked, history: m.lib.history)   // G76
            }
            .toolbar {
                // RTL: trailing = left edge. Profile circle top-left, no action yet (user 19:29). The "חיים שלי" switch stays at the leading (right) edge.
                ToolbarItem(placement: .topBarTrailing) {
                    Button {} label: { Image(systemName: "person.crop.circle.fill").font(.system(size: 30)).foregroundStyle(aviRed) }.buttonStyle(.plain)
                }
                ToolbarItem(placement: .topBarLeading) { Button(action: onExit) { Label("חיים שלי", systemImage: "square.grid.2x2") }.tint(aviRed) }
            }
            .navigationTitle("עמוד הבית").navigationBarTitleDisplayMode(.large)   // G61: system collapse on scroll
            .environment(\.aviZoomNS, zoomNS)
            .aviDestinations()
        }
    }
}
