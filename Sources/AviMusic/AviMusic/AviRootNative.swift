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
            // G43: search is a NORMAL tab (not role: .search) so it stays inside the same bar and the field stays at the top (user 18:45).
            Tab("חיפוש", systemImage: "magnifyingglass", value: 4) { AviSearchB() }   // G58: normal tab (no role: .search), search inside the row of 5 (user 23:34). The field stays at the TOP (AviPages.swift:138 explicit drawer placement).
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
                        // G61: report the mini art's global frame so the full player can grow out of it
                        Art(t: t, size: 36)
                            .background(GeometryReader { g in Color.clear.preference(key: AviMiniArtKey.self, value: g.frame(in: .global)) })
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
            }.padding(.horizontal, 14)
            .onPreferenceChange(AviMiniArtKey.self) { AviZoomBridge.shared.miniArt = $0 }
        }
    }
}
