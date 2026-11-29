import SwiftUI

func bind<V>(_ store: Store, _ kp: WritableKeyPath<AppState, V>) -> Binding<V> {
    Binding(get: { store.state[keyPath: kp] }, set: { store.state[keyPath: kp] = $0 })
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @State private var tick = Date()
    private let minute = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("בית", systemImage: "house") }
            TilesView()
                .tabItem { Label("תחומים", systemImage: "square.grid.2x2") }
            FitView()
                .tabItem { Label("כושר", systemImage: "figure.strengthtraining.traditional") }
            SocialView()
                .tabItem { Label("תוכן", systemImage: "play.rectangle") }
            MoreView()
                .tabItem { Label("עוד", systemImage: "ellipsis") }
        }
        .tint(T.blue)
        .safeAreaInset(edge: .top) {
            if store.shabbatNow(tick) {
                Text("שבת שלום. ההתראות מושתקות עד צאת השבת.")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(T.shab)
            }
        }
        .safeAreaInset(edge: .bottom) { AskBar() }
        .onReceive(minute) { tick = $0 }
    }
}
