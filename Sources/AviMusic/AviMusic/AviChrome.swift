import SwiftUI

// G31: floating capsule tab bar (Apple Music #20/#41/#43, mock preview-chrome-dark/light.png).
// Replaces the system tab bar (hidden per page) so the capsule and the mini-player pill can float.
// Tab labels: "עמוד הבית" as Apple Music names it; פודקאסטים stays in the radio slot (user pick 30.10).
// Uncompiled. Sizes are estimates read from the mock.

// Shared by the expanded bar and the collapsed orb (G77).
// G85 (user 17:39, via main): the "חדש" tab is removed (tab ids keep their numbers - only 1 is gone).
let aviTabItems: [(Int, String, String)] = [
    (0, "עמוד הבית", "house.fill"), (2, "פודקאסטים", "mic.fill"),
    (3, "ספריה", "music.note.list"), (4, "חיפוש", "magnifyingglass")]

struct AviFloatingTabBar: View {
    @Binding var tab: Int
    @Environment(\.colorScheme) private var scheme
    @Namespace private var hl
    var body: some View {
        HStack(spacing: 0) {
            // G77: the minimized branch moved to AviCollapsedChrome (three separate pieces, like Apple)
                ForEach(aviTabItems, id: \.0) { it in
                    Button {
                        if it.0 == 4 && tab == 4 { NotificationCenter.default.post(name: .aviFocusSearchField, object: nil) }   // G77/mock3: a second tap on the search tab focuses the field
                        else { tab = it.0 }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: it.2).font(.system(size: 19, weight: .semibold))
                            Text(it.1).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(tab == it.0 ? aviRed : Color.primary.opacity(0.85))
                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                        .background(selBg(tab == it.0))
                    }.buttonStyle(.aviPress)
                }
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .padding(.horizontal, 20).padding(.bottom, 6)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: tab)
    }

    @ViewBuilder private func selBg(_ active: Bool) -> some View {
        if active {
            Capsule().fill(aviRed.opacity(scheme == .dark ? 0.16 : 0.10)).matchedGeometryEffect(id: "hl", in: hl)
        } else {
            Capsule().fill(.clear)
        }
    }
}

// Readability veil under the floating pair (user screenshot 15:54: page tiles showed through the capsules).
struct AviChromeVeil: View {
    var body: some View {
        LinearGradient(colors: [Color(.systemBackground).opacity(0), Color(.systemBackground).opacity(0.92)], startPoint: .top, endPoint: .bottom)
            .frame(height: 210).allowsHitTesting(false).ignoresSafeArea(edges: .bottom)
    }
}
