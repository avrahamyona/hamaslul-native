import SwiftUI

// G34: library root gets Apple's "נוספו לאחרונה" art grid under the category list (ref #43), and the songs page gets
// Play/Shuffle pills. Uncompiled. Requires G33's AviPill (AviCollectionHeader.swift).
// Honesty: "added recently" is built from the newest favorites, then history; there is no real added-date for history.
struct AviRecentGrid: View {
    @EnvironmentObject var m: AviModel
    var body: some View {
        let items = Array((m.lib.liked + m.lib.history).reduce(into: [AviTrack]()) { acc, t in
            if !acc.contains(where: { $0.id == t.id }) { acc.append(t) } }.prefix(8))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("נוספו לאחרונה").font(.system(size: 22, weight: .bold))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 16) {
                    ForEach(items) { t in
                        Button { m.play(t, in: items) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Art(t: t, size: 170).frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                Text(t.title).font(.system(size: 14)).lineLimit(1)
                                Text(t.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }.buttonStyle(.aviPress)
                    }
                }
            }.padding(.horizontal, 20).padding(.vertical, 12).aviFadeIn()
        }
    }
}

struct AviSongsPills: View {
    @EnvironmentObject var m: AviModel
    let items: [AviTrack]
    var body: some View {
        HStack(spacing: 12) {
            AviPill(title: "ערבוב", icon: "shuffle", primary: false) { if !items.isEmpty { let s = items.shuffled(); m.play(s[0], in: s) } }
            AviPill(title: "הפעלה", icon: "play.fill", primary: true) { if let f = items.first { m.play(f, in: items) } }
        }.padding(.horizontal, 16)
    }
}
