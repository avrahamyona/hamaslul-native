import SwiftUI

// G35: search start page like Apple Music (ref #20/#41): "חיפושים אחרונים" with "נקה" + category tiles in 2 columns.
// Uncompiled. Tiles reuse the Home moods' search phrases; Apple's own categories (Replay, Live...) have no source here.
// G87/G92 (user 19:04, via main, device screenshot): the Vision background-removal rendered INVERTED on device
// (the person was filled with the tile colour and the background stayed). It cannot be verified without a device,
// so it is REVERTED to the proven duotone. Re-attempt only with a CI/device screenshot verifying the mask direction
// (suspect: the alpha of the pixel buffer from generateMaskedImage is misread through CIImage).
final class AviRecentSearches: ObservableObject {
    @Published private(set) var items: [String] = UserDefaults.standard.stringArray(forKey: "aviRecentSearches") ?? []
    func add(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        items.removeAll { $0 == t }; items.insert(t, at: 0); items = Array(items.prefix(10)); save()
    }
    func clear() { items = []; save() }
    private func save() { UserDefaults.standard.set(items, forKey: "aviRecentSearches") }
}

struct AviSearchHome: View {
    @StateObject private var recents = AviRecentSearches()
    var showRecents = false   // G90 (approved mock): recents appear ONLY after a tap on the field; the rest state shows categories alone
    var onPick: (String) -> Void
    // Each tile has its OWN artist (distinct names) or a texture; no photo repeats (user 17:34): see uniqueURL below.
    private struct Tile: Identifiable { var id: String { title }; var title: String; var query: String; var color: Color; var artist: String? }
    private let tiles: [Tile] = [
        Tile(title: "ים תיכוני", query: "מוזיקה פופ ים תיכונית", color: Color(hex: 0xD9482E), artist: "אייל גולן"),
        Tile(title: "ערבית", query: "מוזיקה ערבית אמיתית", color: Color(hex: 0x2E7BD9), artist: "אום כלתום"),
        Tile(title: "יהודית", query: "מוזיקה יהודית", color: Color(hex: 0x7A3AD9), artist: "מרדכי בן דוד"),
        Tile(title: "שירי שבת", query: "שירי שבת", color: Color(hex: 0x2EA86B), artist: nil),
        Tile(title: "רגוע", query: "שירים רגועים", color: Color(hex: 0xC9892E), artist: "עידן רייכל"),
        Tile(title: "להיטים", query: "להיטים", color: Color(hex: 0xC93A7A), artist: "עומר אדם")]
    @ObservedObject private var photos = AviArtistPhotos.shared
    @ObservedObject private var tileArt = AviTileArt.shared   // G92: query-art for tiles with no artist photo
    // First tile to claim a URL keeps it; a later tile with the same URL falls back to its texture.
    private func photo(for t: Tile) -> URL? {
        guard let n = t.artist, let u = photos.url(n) else { return nil }
        for o in tiles { if o.id == t.id { return u }; if let on = o.artist, photos.url(on) == u { return nil } }
        return u
    }
    @ViewBuilder private func tileBody(_ t: Tile) -> some View {
        ZStack(alignment: .bottomLeading) {
            t.color
            Circle().fill(.white.opacity(0.14)).frame(width: 120).offset(x: 50, y: -30)   // texture for tiles without a photo
            if let u = photo(for: t) ?? tileArt.url(t.artist == nil ? t.query : nil) {
                // G92: the pre-0.5.52 duotone is BACK for artist photos; a tile with no artist photo (text-only,
                // e.g. שירי שבת) gets a one-time YouTube-search cover with the same duotone treatment, as he asked.
                AsyncImage(url: u) { ph in
                    if case .success(let i) = ph { i.resizable().aspectRatio(contentMode: .fill).grayscale(1).colorMultiply(t.color).blendMode(.normal).aviDrift() } else { Color.clear }
                }.frame(width: 96, height: 112).clipped().offset(x: 62, y: 8)
            }
            Text(t.title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).padding(12)
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 100)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear { if let n = t.artist { photos.load(n) } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if showRecents && !recents.items.isEmpty {
                // G90 mock 3: each row opens with a small clock icon ("history"); "נקה" sits on the title line.
                HStack { Text("חיפושים אחרונים").font(.system(size: 20, weight: .bold)); Spacer()
                    Button("נקה") { recents.clear() }.foregroundStyle(aviRed) }
                ForEach(recents.items, id: \.self) { s in
                    Button { onPick(s) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock").foregroundStyle(.secondary).frame(width: 28)
                            Text(s).foregroundStyle(.primary); Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.aviPress)
                }
            }
            if !showRecents {
                Text("עיון לפי קטגוריה").font(.system(size: 20, weight: .bold)).padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                    ForEach(tiles) { t in
                        Button { onPick(t.query) } label: { tileBody(t) }.buttonStyle(.aviPress)
                    }
                }.aviFadeIn()
            }
        }.padding(.horizontal, 20)
    }
    // Call from AviSearchB when a search is submitted.
    static func remember(_ s: String) { var a = UserDefaults.standard.stringArray(forKey: "aviRecentSearches") ?? []
        let t = s.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        a.removeAll { $0 == t }; a.insert(t, at: 0); UserDefaults.standard.set(Array(a.prefix(10)), forKey: "aviRecentSearches") }
}
