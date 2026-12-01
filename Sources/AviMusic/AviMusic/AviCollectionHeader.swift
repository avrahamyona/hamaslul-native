import SwiftUI

// G33: Apple-Music-style album/playlist header (mock preview-album-dark/light.png, ref #43 1:36, #49 0:10). Uncompiled.
// Pills: "ערבוב" grey, "הפעלה" red in light / white in dark, side by side.
struct AviPill: View {
    let title: String; let icon: String; let primary: Bool
    @Environment(\.colorScheme) private var scheme
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .foregroundStyle(primary ? (scheme == .dark ? Color.black : Color.white) : aviRed)
                .background(primary ? (scheme == .dark ? Color.white : aviRed) : Color(.secondarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }.buttonStyle(.aviPress)
    }
}

struct AviCollectionHeader: View {
    @Environment(\.colorScheme) private var scheme
    let coverURL: URL?
    let title: String
    let subtitle: String      // artist (red, like Apple)
    let info: String          // e.g. "ים תיכוני · 2017" or "74 שירים · 5 שעות"
    var onPlay: () -> Void
    var onShuffle: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            Cover(url: coverURL, size: 250).shadow(color: .black.opacity(0.25), radius: 12, y: 6).padding(.bottom, 10)
            Text(title).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center)
            if !subtitle.isEmpty { Text(subtitle).font(.system(size: 20)).foregroundStyle(aviRed) }
            if !info.isEmpty { Text(info).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary) }
            HStack(spacing: 28) {      // G45: round buttons like the approved album mock: shuffle, big play (white in dark, red in light)
                Button(action: onShuffle) {
                    Image(systemName: "shuffle").font(.system(size: 18, weight: .semibold)).foregroundStyle(.primary)
                        .frame(width: 48, height: 48).background(Circle().fill(Color(.secondarySystemFill)))
                }.buttonStyle(.plain)
                Button(action: onPlay) {
                    Image(systemName: "play.fill").font(.system(size: 26, weight: .bold))
                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        .frame(width: 66, height: 66).background(Circle().fill(scheme == .dark ? Color.white : aviRed))
                }.buttonStyle(.plain)
            }.padding(.top, 12)
        }
    }
}
