import SwiftUI

@main
struct HamaslulSheliApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.light)
        }
    }
}
