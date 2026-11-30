import SwiftUI

// Home launcher: two squares. 1 = "חיים שלי" (everything that was in the app), 2 = "אבי מיוזיק" (native port).
enum AppSpace { case hamaslul, avi }

struct LauncherView: View {
    @EnvironmentObject var store: Store
    @StateObject private var avi = AviModel()
    @State private var space: AppSpace? = nil

    var body: some View {
        ZStack {
            switch space {
            case .none:
                launcher.transition(.opacity)
            case .some(.hamaslul):
                RootView().overlay(alignment: .topLeading) { backButton }.transition(.opacity)
            case .some(.avi):
                AviRoot(onExit: { withAnimation { space = nil } })
                    .environmentObject(avi).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: space)
    }

    private var backButton: some View {
        Button { space = nil } label: {
            Image(systemName: "square.grid.2x2.fill").font(.system(size: 15, weight: .bold))
                .foregroundStyle(T.charcoal).frame(width: 36, height: 36)
                .background(T.orange).clipShape(Circle())
        }
        .padding(.leading, 12).padding(.top, 4)
    }

    private var launcher: some View {
        VStack(spacing: 18) {
            Text(store.greeting).font(.system(size: 26, weight: .heavy)).foregroundStyle(T.charcoal)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 30)
            Spacer()
            HStack(spacing: 18) {
                square(title: "חיים שלי", icon: "house.fill", bg: T.charcoal, fg: .white) { space = .hamaslul }
                square(title: "אבי מיוזיק", icon: "music.note", bg: Color(hex: 0xFA2D48), fg: .white) { space = .avi }
            }
            .padding(.horizontal, 24)
            Spacer()
        }
        .background(Color.white)
    }

    private func square(title: String, icon: String, bg: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 44, weight: .semibold))
                Text(title).font(.system(size: 20, weight: .heavy))
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
