import SwiftUI

// G39b: native iOS 26.1+ layer (device runs iOS 27.2.1, builder CI is macos-26 with the iOS 26 SDK).
// System Liquid-Glass tab bar that minimizes on scroll down, and the mini-player as the system bottom accessory
// that goes inline when the bar minimizes. iOS 17-25 keep the custom capsule layer in AviViews.customRoot.
//
// G91 (user 18:07, via main, URGENT): the pre-G77 native chrome (0.5.51) was "perfect" for him, so the custom
// G77 layer is reverted here. His ONE requested change: the search tab as a separate corner orb. role: .search
// makes iOS render exactly that natively - expanded: the orb floats beside the row; minimized (scrolled down):
// home orb | mini accessory | search orb, the standard iOS 26 layout.
// G85 (user 17:39, via main): the "חדש" tab stays deleted - 4 tabs, no leftovers.
// G69 history note: role: .search was rejected once (G67a) because it also auto-focused the search field and
// raised the keyboard on entry. G91 explicitly asks for the orb; if the auto-focus returns and he dislikes it,
// the fallback is a plain tab (value: 4, no role) which loses the orb. UNVERIFIED until a CI/device screenshot.
// API names from the iOS 26 SDK as I know them (tabBarMinimizeBehavior, tabViewBottomAccessory,
// tabViewBottomAccessoryPlacement): the builder's CI is the first check; if one name is wrong, drop this file
// and the #available branch - the custom layer in AviViews still works.

@available(iOS 26.1, *)
struct AviRootNative: View {
    @EnvironmentObject var m: AviModel
    var onExit: () -> Void
    @Binding var tab: Int
    @Binding var showFull: Bool
    var body: some View {
        TabView(selection: $tab) {
            Tab("עמוד הבית", systemImage: "house.fill", value: 0) { AviHomeApple(onExit: onExit) }
            Tab("פודקאסטים", systemImage: "mic.fill", value: 2) { PodcastsTab() }
            Tab("ספריה", systemImage: "music.note.list", value: 3) { AviLibraryView() }
            // G91: the only change he asked for - search is a separate corner orb (system role), rest unchanged.
            Tab("חיפוש", systemImage: "magnifyingglass", value: 4, role: .search) { AviSearchB() }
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
                // G91: the custom inline magnifier circle (G69) is REMOVED - with role: .search the system renders
                // its own separate search orb next to the accessory, exactly the corner orb he asked for.
            }.padding(.horizontal, 14)
        }
    }
}
