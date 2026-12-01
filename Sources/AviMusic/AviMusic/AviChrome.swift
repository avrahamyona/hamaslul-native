import SwiftUI

// G31: floating capsule tab bar (Apple Music #20/#41/#43, mock preview-chrome-dark/light.png).
// Replaces the system tab bar (hidden per page) so the capsule and the mini-player pill can float.
// Tab labels: "עמוד הבית" as Apple Music names it; פודקאסטים stays in the radio slot (user pick 30.10).
// Uncompiled. Sizes are estimates read from the mock.

struct AviFloatingTabBar: View {
    @Binding var tab: Int
    @Environment(\.colorScheme) private var scheme
    private let items: [(Int, String, String)] = [
        (0, "עמוד הבית", "house.fill"), (1, "חדש", "square.grid.2x2.fill"), (2, "פודקאסטים", "mic.fill"),
        (3, "ספריה", "music.note.list"), (4, "חיפוש", "magnifyingglass")]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { it in
                Button { tab = it.0 } label: {
                    VStack(spacing: 3) {
                        Image(systemName: it.2).font(.system(size: 19, weight: .semibold))
                        Text(it.1).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(tab == it.0 ? aviRed : Color.primary.opacity(0.85))
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(Capsule().fill(tab == it.0 ? aviRed.opacity(scheme == .dark ? 0.16 : 0.10) : .clear))
                }.buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .padding(.horizontal, 20).padding(.bottom, 6)
    }
}

// Readability veil under the floating pair (user screenshot 15:54: page tiles showed through the capsules).
struct AviChromeVeil: View {
    var body: some View {
        LinearGradient(colors: [Color(.systemBackground).opacity(0), Color(.systemBackground).opacity(0.92)], startPoint: .top, endPoint: .bottom)
            .frame(height: 210).allowsHitTesting(false).ignoresSafeArea(edges: .bottom)
    }
}
