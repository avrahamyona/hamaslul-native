import SwiftUI

// G37: "חדש" with a featured release + "יצאו לאחרונה מהאמנים שלך" shelf above the existing genre tiles
// (mock preview-new-dark/light.png, ref #41 0:05-0:08). Uncompiled.
// Honesty: no editorial feed. Data = releases of the user's most recent distinct artists (AviNav.artist + AviAPI.releases),
// newest by year string. Year is the only date available, so "newest" is by year, ties keep source order.
@MainActor final class AviNewReleases: ObservableObject {
    @Published var items: [AviAlbumRef] = []
    @Published var busy = true
    func load(from tracks: [AviTrack]) async {
        var seen = Set<String>(); var artists: [AviTrack] = []
        for t in tracks where !t.artist.isEmpty && seen.insert(AviAPI.norm(t.artist)).inserted { artists.append(t); if artists.count == 6 { break } }
        var all: [AviAlbumRef] = []; var ids = Set<String>()
        for t in artists {
            if let a = await AviNav.artist(for: t) {
                for r in await AviAPI.releases(a.id) where ids.insert(r.id).inserted { all.append(r) }
            }
        }
        items = all.sorted { (Int($0.year) ?? 0) > (Int($1.year) ?? 0) }.prefix(12).map { $0 }
        busy = false
    }
}

struct AviNewHero: View {
    @StateObject private var vm = AviNewReleases()
    @EnvironmentObject var m: AviModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let hero = vm.items.first {
                NavigationLink(value: hero) {
                    ZStack(alignment: .bottomLeading) {
                        Cover(url: hero.thumb, size: 340).frame(maxWidth: .infinity).frame(height: 340).clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hero.title).font(.system(size: 24, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                            Text([hero.artistName, hero.year].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
                        }.padding(16)
                    }.frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }.buttonStyle(.aviPress).aviFadeIn()
            }
            ReleaseShelf(title: "יצאו לאחרונה מהאמנים שלך", items: Array(vm.items.dropFirst()))
            if vm.busy { ProgressView().frame(maxWidth: .infinity) }
        }
        .padding(.horizontal, vm.items.isEmpty ? 0 : 4)
        .task { await vm.load(from: m.lib.liked + m.lib.history) }
    }
}
