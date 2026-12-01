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
    private let moods: [(String, String)] = [
        ("מוזיקה ים תיכונית", "מוזיקה פופ ים תיכונית"), ("מוזיקה ערבית", "מוזיקה ערבית אמיתית"),
        ("מוזיקה יהודית", "מוזיקה יהודית"), ("שירי שבת", "שירי שבת"), ("שירים לפי מצב רוח", "שירים רגועים")]
    @State private var picked: [AviTrack] = []
    @State private var pickedTitle = ""
    @State private var busy = false
    private let tints: [Color] = [Color(hex: 0xD9482E), Color(hex: 0x2E7BD9), Color(hex: 0x7A3AD9), Color(hex: 0x2EA86B), Color(hex: 0xC9892E)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AviScrollProbe()
                    Text("עמוד הבית").font(.system(size: 34, weight: .bold)).padding(.horizontal, 20)
                    Divider().padding(.horizontal, 20)
                    if !m.lib.history.isEmpty {
                        AviHomeHeroCard(tracks: Array(m.lib.history.prefix(6)))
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
                    AviVibesSection().aviFadeIn()
                    AviShelfHeader(title: "תחנות לפי סגנון").aviFadeIn()
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                        ForEach(Array(moods.enumerated()), id: \.offset) { i, mood in
                            Button { run(mood) } label: {
                                Text(mood.0).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 110, alignment: .bottomLeading).padding(12)
                                    .background(LinearGradient(colors: [tints[i % tints.count], tints[i % tints.count].opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }.buttonStyle(.aviPress)
                        }
                    }.padding(.horizontal, 20).aviFadeIn()
                    if busy { ProgressView().frame(maxWidth: .infinity) }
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
    private func run(_ mood: (String, String)) {
        busy = true; pickedTitle = mood.0
        Task {
            let r = await AviAPI.search(mood.1)
            picked = Array(r.filter { $0.dur > 60 && $0.dur < 600 }.prefix(30))
            busy = false
        }
    }
}
