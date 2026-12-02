import SwiftUI
import Vision

// G35: search start page like Apple Music (ref #20/#41): "חיפושים אחרונים" with "נקה" + category tiles in 2 columns.
// Uncompiled. Tiles reuse the Home moods' search phrases; Apple's own categories (Replay, Live...) have no source here.

// G87 (user 17:41, via main): the category-tile artist photos kept their original background and looked bad.
// Free fix, fully on-device: Vision's VNGenerateForegroundInstanceMaskRequest (iOS 17+) lifts the person
// (body + face) out of the photo; the cut-out keeps its natural colours and sits at the same tile edge.
// No server, no account. Cached in memory + on disk; until a cut-out is ready the old duotone shows.
@MainActor final class AviCutoutCache: ObservableObject {
    static let shared = AviCutoutCache()
    @Published private(set) var images: [URL: UIImage] = [:]
    private var pending = Set<URL>()
    private static var dir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("avi-cutouts", isDirectory: true) }
    private static func file(_ url: URL) -> URL { dir.appendingPathComponent(url.absoluteString.data(using: .utf8)!.base64EncodedString().replacingOccurrences(of: "/", with: "_")) }

    func image(for url: URL) -> UIImage? {
        if let i = images[url] { return i }
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: Self.file(url)), let i = UIImage(data: d) { images[url] = i; return i }
        guard pending.insert(url).inserted else { return nil }
        Task {
            let img = await Self.cutout(url)
            if let img { images[url] = img; if let d = img.pngData() { try? d.write(to: Self.file(url)) } }
            pending.remove(url)
        }
        return nil
    }

    /// The person without the photo's background, or nil when Vision finds no subject (the duotone stays).
    private static func cutout(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url), let ui = UIImage(data: data), let cg = ui.cgImage else { return nil }
        return await Task.detached(priority: .utility) {
            let req = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            guard let _ = try? handler.perform([req]), let result = req.results?.first else { return nil }
            let all = IndexSet(integersIn: 0..<result.allInstances.count)
            guard let buf = try? result.generateMaskedImage(ofInstances: all, from: handler, croppedToInstancesExtent: true) else { return nil }
            let ci = CIImage(cvPixelBuffer: buf)
            guard let out = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
            return UIImage(cgImage: out)
        }.value
    }
}

// One category-tile photo (G87): the Vision cut-out in natural colours when ready, the old duotone until then.
private struct AviCutoutImage: View {
    let url: URL
    let tint: Color
    @ObservedObject private var cutouts = AviCutoutCache.shared
    var body: some View {
        Group {
            if let img = cutouts.image(for: url) {
                Image(uiImage: img).resizable().aspectRatio(contentMode: .fill).aviDrift()
            } else {
                AsyncImage(url: url) { ph in
                    if case .success(let i) = ph { i.resizable().aspectRatio(contentMode: .fill).grayscale(1).colorMultiply(tint).aviDrift() } else { Color.clear }
                }
            }
        }.frame(width: 96, height: 112).clipped()
    }
}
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
            if let u = photo(for: t) {
                AviCutoutImage(url: u, tint: t.color).offset(x: 62, y: 8)   // G87: subject cut-out at the same edge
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
