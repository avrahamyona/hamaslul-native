import SwiftUI

func bind<V>(_ store: Store, _ kp: WritableKeyPath<AppState, V>) -> Binding<V> {
    Binding(get: { store.state[keyPath: kp] }, set: { store.state[keyPath: kp] = $0 })
}

// Wraps each tab's content. safeAreaInset is applied INSIDE the tab, where the
// tab bar owns the bottom safe area, so the ask bar always lands above the tab
// bar instead of covering it.
struct Screen<Content: View>: View {
    @EnvironmentObject var store: Store
    let now: Date
    @ViewBuilder var content: Content

    var body: some View {
        content
            .safeAreaInset(edge: .top) {
                if store.shabbatNow(now) {
                    Text("שבת שלום. ההתראות מושתקות עד צאת השבת.")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(T.shab)
                }
            }
            .safeAreaInset(edge: .bottom) { AskBar() }
    }
}

enum AppTab: Int {
    case home = 0, tiles, fit, social, more
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var tick = Date()
    @State private var selection: AppTab = AppTab(rawValue: UserDefaults.standard.integer(forKey: "startTab")) ?? .home
    private let minute = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $selection) {
            Screen(now: tick) { HomeView(selectedTab: $selection) }
                .tabItem { Label("בית", systemImage: "house") }
                .tag(AppTab.home)
            Screen(now: tick) { TilesView() }
                .tabItem { Label("תחומים", systemImage: "square.grid.2x2") }
                .tag(AppTab.tiles)
            Screen(now: tick) { FitView() }
                .tabItem { Label("כושר", systemImage: "figure.strengthtraining.traditional") }
                .tag(AppTab.fit)
            Screen(now: tick) { SocialView() }
                .tabItem { Label("תוכן", systemImage: "play.rectangle") }
                .tag(AppTab.social)
            Screen(now: tick) { MoreView() }
                .tabItem { Label("עוד", systemImage: "ellipsis") }
                .tag(AppTab.more)
        }
        .tint(T.blue)
        .onReceive(minute) { tick = $0 }
        .onOpenURL { url in
            if url.scheme == "hamaslul", url.host == "add" {
                selection = .home
                store.pendingAddFocus = true
            }
        }
    }
}
