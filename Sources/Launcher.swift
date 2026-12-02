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
            } else if shot == "album" {
                // CI only: opens the first catalogue album for "אייל גולן" so the album page can be screenshotted.
                AviAlbumShot().environmentObject(avi).environment(\.layoutDirection, .rightToLeft)
            } else if shot == "artist" {
                // CI only: opens the first catalogue artist for "אייל גולן" so the artist page can be screenshotted.
                AviArtistShot().environmentObject(avi).environment(\.layoutDirection, .rightToLeft)
            } else if shot == "player" || shot == "playerpop" {
                // CI only: the full player with a sample paused song ("playerpop" also opens the artist pop-over).
                AviPlayerShot().environmentObject(avi).environment(\.layoutDirection, .rightToLeft)
            } else if shot == "queue" {
                // CI only: the queue page with a sample queue (G63).
                AviQueueShot().environmentObject(avi).environment(\.layoutDirection, .rightToLeft)
            } else if shot == "search" {
                // CI only: the search page (G69 custom field).
                NavigationStack { AviSearchB() }.environmentObject(AviChromeState()).environmentObject(avi).environment(\.layoutDirection, .rightToLeft)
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
        case "podcasts": tab = 2
        case "library": tab = 3
        case "search": tab = 4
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

    // G50: launcher style C (user pick 20:38, mock preview-launch-C.png). Only the look changed: same greeting, same two entries,
    // same actions (space = .hamaslul / .avi). Uncompiled, not device-verified.
    private var launcher: some View {
        ZStack(alignment: .top) {
            Color.white.ignoresSafeArea()
                .overlay(alignment: .top) {
                    Circle().fill(T.orange.opacity(0.14)).frame(width: 520, height: 520).offset(x: -170, y: -250).allowsHitTesting(false)
                }
                .clipped()
            VStack(spacing: 18) {
                Text(store.greeting).font(.system(size: 30, weight: .heavy)).foregroundStyle(T.charcoal)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 30)
                Spacer(minLength: 12)
                bigCard(title: "חיים שלי", icon: "house.fill") { space = .hamaslul }
                strip(title: "אבי מיוזיק", icon: "music.note") { space = .avi }
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 24)
        }
    }

    private func bigCard(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                Circle().fill(.white.opacity(0.18)).frame(width: 170, height: 170).blur(radius: 2).offset(x: -30, y: 120).frame(maxWidth: .infinity, alignment: .trailing)
                VStack(alignment: .leading) {
                    Image(systemName: icon).font(.system(size: 64, weight: .semibold))
                    Spacer()
                    Text(title).font(.system(size: 34, weight: .heavy))
                }
                .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 300)
            .background(LinearGradient(colors: [T.orange, Color(hex: 0xE5552A)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
    }

    private func strip(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 30, weight: .semibold))
                Text(title).font(.system(size: 26, weight: .heavy))
                Spacer()
            }
            .foregroundStyle(.white).padding(.horizontal, 24)
            .frame(maxWidth: .infinity).frame(height: 120)
            .background(LinearGradient(colors: [Color(hex: 0xFF5A6E), Color(hex: 0xFA2D48)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 14, y: 7)
        }
        .buttonStyle(.plain)
    }
}

// CI screenshot helper (verification only): never reached without the -aviShot album launch argument.
struct AviAlbumShot: View {
    @StateObject private var chrome = AviChromeState()
    @State private var ref: AviAlbumRef?
    var body: some View {
        NavigationStack {
            if let r = ref { AlbumView(ref: r).environmentObject(chrome) } else { ProgressView() }
        }
        .task { ref = await AviAPI.searchAlbums("אייל גולן").first }
    }
}

struct AviArtistShot: View {
    @StateObject private var chrome = AviChromeState()
    @State private var artist: AviArtist?
    var body: some View {
        NavigationStack {
            if let a = artist { ArtistView(artist: a).environmentObject(chrome) } else { ProgressView() }
        }
        .task { artist = await AviAPI.searchArtists("אייל גולן").first }
    }
}

struct AviPlayerShot: View {
    @EnvironmentObject var m: AviModel
    var body: some View {
        FullPlayer()
            .onAppear {
                m.queue = [AviTrack(id: "fIxoDIR8JNk", title: "שיר לבדיקה", artist: "אייל גולן", dur: 214)]
                m.index = 0
            }
    }
}

struct AviQueueShot: View {
    @EnvironmentObject var m: AviModel
    var body: some View {
        QueueView()
            .onAppear {
                m.queue = [AviTrack(id: "fIxoDIR8JNk", title: "שיר לבדיקה", artist: "אייל גולן", dur: 214),
                           AviTrack(id: "a1", title: "השיר הבא", artist: "עומר אדם", dur: 200),
                           AviTrack(id: "a2", title: "שיר שלישי", artist: "נועה קירל", dur: 190),
                           AviTrack(id: "a3", title: "שיר רביעי", artist: "סטטיק ובן אל", dur: 180)]
                m.index = 0
            }
    }
}
