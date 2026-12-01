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
                    Art(t: t, size: 340).frame(maxWidth: .infinity).frame(height: 340).clipped().blur(radius: 0)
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

struct AviHomeApple: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    var onExit: () -> Void
    @State private var picked: [AviTrack] = []
    @State private var pickedTitle = "" 

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AviScrollProbe()
                    Text("עמוד הבית").font(.system(size: 34, weight: .bold)).padding(.horizontal, 20)
                    Divider().padding(.horizontal, 20)
                    AviHomeMixes { tracks, title in picked = tracks; pickedTitle = title }
                    if !m.lib.history.isEmpty {
                        AviShelfHeader(title: "הושמעו לאחרונה").aviFadeIn()
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(m.lib.history.prefix(15)) { t in
                                    Button { m.play(t) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Art(t: t, size: 170).frame(width: 170, height: 170).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            Text(t.title).font(.system(size: 14)).lineLimit(1).frame(width: 170, alignment: .leading)
                                            Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).frame(width: 170, alignment: .leading)
                                        }
                                    }.buttonStyle(.aviPress)
                                }
                            }.padding(.horizontal, 20).scrollTargetLayout()
                        }.scrollTargetBehavior(.viewAligned).aviFadeIn()
                    }
                    if !picked.isEmpty {
                        AviShelfHeader(title: pickedTitle)
                        ForEach(picked) { t in TrackRow(t: t, list: picked).padding(.horizontal, 20) }
                    }
                }
                .padding(.bottom, 190)
            }
            .aviTracksScroll(chrome)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(action: onExit) { Label("חיים שלי", systemImage: "square.grid.2x2") }.tint(aviRed) } }
            .navigationBarTitleDisplayMode(.inline)
            .aviDestinations()
        }
    }
}
