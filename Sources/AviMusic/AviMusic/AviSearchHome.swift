import SwiftUI

// G35: search start page like Apple Music (ref #20/#41): "חיפושים אחרונים" with "נקה" + category tiles in 2 columns.
// Uncompiled. Tiles reuse the Home moods' search phrases; Apple's own categories (Replay, Live...) have no source here.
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
    var onPick: (String) -> Void
    private let tiles: [(String, String, Color)] = [
        ("ים תיכוני", "מוזיקה פופ ים תיכונית", Color(hex: 0xD9482E)), ("ערבית", "מוזיקה ערבית אמיתית", Color(hex: 0x2E7BD9)),
        ("יהודית", "מוזיקה יהודית", Color(hex: 0x7A3AD9)), ("שירי שבת", "שירי שבת", Color(hex: 0x2EA86B)),
        ("רגוע", "שירים רגועים", Color(hex: 0xC9892E)), ("להיטים", "להיטים", Color(hex: 0xC93A7A))]
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !recents.items.isEmpty {
                HStack { Text("חיפושים אחרונים").font(.system(size: 20, weight: .bold)); Spacer()
                    Button("נקה") { recents.clear() }.foregroundStyle(aviRed) }
                ForEach(recents.items, id: \.self) { s in
                    Button { onPick(s) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).frame(width: 28)
                            Text(s).foregroundStyle(.primary); Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.aviPress)
                }
            }
            Text("עיון לפי קטגוריה").font(.system(size: 20, weight: .bold)).padding(.top, 6)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                ForEach(tiles, id: \.0) { t in
                    Button { onPick(t.1) } label: {
                        Text(t.0).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 100, alignment: .bottomLeading).padding(12)
                            .background(t.2).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }.buttonStyle(.aviPress)
                }
            }.aviFadeIn()
        }.padding(.horizontal, 20)
    }
    // Call from AviSearchB when a search is submitted.
    static func remember(_ s: String) { var a = UserDefaults.standard.stringArray(forKey: "aviRecentSearches") ?? []
        let t = s.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        a.removeAll { $0 == t }; a.insert(t, at: 0); UserDefaults.standard.set(Array(a.prefix(10)), forKey: "aviRecentSearches") }
}
