import SwiftUI

// Home launcher: two squares. 1 = "חיים שלי" (everything that was in the app), 2 = "אבי מיוזיק" (native port).
enum AppSpace { case hamaslul, avi }

struct LauncherView: View {
    @EnvironmentObject var store: Store
    @StateObject private var avi = AviModel()
    @State private var space: AppSpace? = nil

    // CI screenshot hook (verification only). Set by `xcrun simctl launch ... -aviShot <mode>`;
    // never present in normal use, so a real install always lands on the launcher.
    private var shot: String { UserDefaults.standard.string(forKey: "aviShot") ?? "" }

    var body: some View {
        Group {
            if shot == "stats" {
                NavigationStack { StatsView() }
                    .environment(\.layoutDirection, .rightToLeft)
                    .onAppear {
                        let s = AviStats.shared
                        s.add(2640, artist: "אייל גולן"); s.add(1530, artist: "עומר אדם"); s.add(720, artist: "נועה קירל")
                        s.flush()
                    }
            } else if shot == "menu" {
                // Static replica of the G5 TrackRow menu items: a Menu cannot be forced open
                // without a tap, so this lists the same labels/icons for visual verification only.
                NavigationStack {
                    List {
                        Label("אהבתי", systemImage: "heart")
                        Label("נגן הבא", systemImage: "text.insert")
                        Label("יצירת תחנה", systemImage: "dot.radiowaves.left.and.right")
                        Label("מעבר לאומן", systemImage: "music.mic")
                        Label("מעבר לאלבום", systemImage: "square.stack")
                        Label("הוסף לסוף התור", systemImage: "text.badge.plus")
                        Label("שתף", systemImage: "square.and.arrow.up")
                        Label("הוסף לפלייליסט", systemImage: "music.note.list")
                    }
                    .navigationTitle("תפריט שיר (G5)")
                }
                .environment(\.layoutDirection, .rightToLeft)
            } else {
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
                .onAppear { applyShot() }
            }
        }
    }

    private func applyShot() {
        let tab: Int
        switch shot {
        case "home": tab = 0
        case "browse": tab = 1
        case "radio": tab = 2
        case "library": tab = 3
        case "search": tab = 4
        case "podcasts": tab = 5
        case "loading":
            avi.queue = [AviTrack(id: "fIxoDIR8JNk", title: "שיר לבדיקה", artist: "אייל גולן", dur: 214)]
            avi.index = 0; avi.loading = true
            tab = 0
        case "error":
            avi.queue = [AviTrack(id: "bad-id", title: "שיר לבדיקה", artist: "אייל גולן", dur: 214)]
            avi.index = 0; avi.message = "השיר לא זמין כרגע"
            tab = 0
        case "toast":
            avi.queue = [AviTrack(id: "fIxoDIR8JNk", title: "שיר לבדיקה", artist: "אייל גולן", dur: 214)]
            avi.index = 0; avi.toast = "נוסף לסוף התור"
            tab = 0
        default: return
        }
        UserDefaults.standard.set(tab, forKey: "aviTab")
        space = .avi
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
