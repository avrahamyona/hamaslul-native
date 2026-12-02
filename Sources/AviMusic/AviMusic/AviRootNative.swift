import SwiftUI

// G39b: native iOS 26+ layer (device runs iOS 27.2.1, builder CI is macos-26 with the iOS 26 SDK).
// System Liquid-Glass tab bar that minimizes on scroll down (works for Lists too), and the mini-player as the system
// bottom accessory that goes inline when the bar minimizes. iOS 17-25 keep the custom capsule from G31/G39.
// Uncompiled. API names from the iOS 26 SDK as I know them (tabBarMinimizeBehavior, tabViewBottomAccessory,
// tabViewBottomAccessoryPlacement): the builder's CI is the first check; if one name is wrong, drop this file and
// the #available branch, the custom layer still works.

@available(iOS 26.1, *)
struct AviRootNative: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    @Binding var tab: Int
    @Binding var showFull: Bool
    var body: some View {
        TabView(selection: $tab) {
            Tab("עמוד הבית", systemImage: "house.fill", value: 0) { AviHomeApple(onExit: onExit) }
            Tab("חדש", systemImage: "square.grid.2x2.fill", value: 1) { AviBrowse() }
            Tab("פודקאסטים", systemImage: "mic.fill", value: 2) { PodcastsTab() }
            Tab("ספריה", systemImage: "music.note.list", value: 3) { AviLibraryView() }
            // G69 (user 07:52, via main): search is a PLAIN tab again - in the expanded bar it stays inside the row of 5
            // (the role:.search experiment of G67a made iOS render it as a separated orb even when expanded, CI s0548-home,
            // and auto-activated the search field + keyboard on entry, which he rejected). The minimized magnifier comes
            // from AviNativeMini below instead. Supersedes G67a; the field stays at the TOP of the search page.
            Tab("חיפוש", systemImage: "magnifyingglass", value: 4) { AviSearchB() }
        }
        .tint(aviRed)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: m.current != nil) { AviNativeMini { showFull = true } }
    }
}

@available(iOS 26.1, *)
struct AviNativeMini: View {
    @EnvironmentObject var m: AviModel
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    var open: () -> Void
    var body: some View {
        if let t = m.current {
            HStack(spacing: 12) {
                Button(action: open) {
                    HStack(spacing: 10) {
                        Art(t: t, size: 36)
                        VStack(alignment: .leading, spacing: 0) {       // G49: title and artist also in the collapsed (inline) mini, as in the 20:21 video
                            Text(t.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(t.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                // G49: order as in the 20:21 video: next sits next to the title, play is the left-most. Collapsed: play only.
                if placement != .inline { Button { m.next() } label: { Image(systemName: "forward.fill") } }
                Button { m.toggle() } label: { Image(systemName: m.isPlaying ? "pause.fill" : "play.fill") }
                // G69 (user 07:52: minimized = home on the right, mini in the middle, search circle on the left, "מושלם"):
                // when the bar minimizes, the accessory goes inline and carries our own magnifier at its trailing (left)
                // end; tapping it jumps to the search tab through the G63 notification. UNVERIFIED: how the system
                // renders the circle inside its glass accessory container - the CI screenshot decides the final look.
                if placement == .inline {
                    Button { NotificationCenter.default.post(name: .aviOpenSearch, object: nil) } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(.ultraThinMaterial))
                            .contentShape(Circle())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 14)
        }
    }
}
