import SwiftUI
import UIKit

// G53: Apple-Music album page (mock preview-album-v4, Apple video video-1a127a15 s24-40). Uncompiled.
// Full-page colour taken from the cover, centred square cover, translucent "+" / white "הפעלה" capsule /
// translucent shuffle, numbered rows without thumbnails, "..." per row. Uses the existing AviSongMenu,
// AviStarStore and AviCollectionHeader-independent controls. The colour is an AVERAGE of the cover darkened,
// an ESTIMATE of Apple's own colour pick.

enum AviCoverColor {
    @MainActor private static var cache: [URL: Color] = [:]
    @MainActor static func color(for url: URL?) async -> Color? {
        guard let url else { return nil }
        if let c = cache[url] { return c }
        guard let (data, _) = try? await URLSession.shared.data(from: url), let ui = UIImage(data: data), let cg = ui.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var r = Double(px[0]) / 255, g = Double(px[1]) / 255, b = Double(px[2]) / 255
        let mx = max(r, g, b), mn = min(r, g, b)
        if mx - mn < 0.18 {                      // washed-out cover: push toward its strongest channel so the page is not grey
            let boost = 0.18 - (mx - mn)
            if mx == r { r += boost } else if mx == g { g += boost } else { b += boost }
        }
        let c = Color(red: min(1, r * 0.78), green: min(1, g * 0.78), blue: min(1, b * 0.78))
        cache[url] = c
        return c
    }
}

struct AlbumView: View {
    @EnvironmentObject var m: AviModel
    @EnvironmentObject private var chrome: AviChromeState
    @ObservedObject private var stars = AviStarStore.shared
    let ref: AviAlbumRef
    @State private var detail: AviAlbumDetail?
    @State private var failed = false
    @State private var tint: Color = Color(red: 0.12, green: 0.14, blue: 0.2)

    private var cover: URL? { ref.thumb ?? detail?.tracks.first?.thumb }
    private var glass: Color { Color.white.opacity(0.22) }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                AviScrollProbe()
                Cover(url: cover, size: 280).shadow(color: .black.opacity(0.35), radius: 18, y: 8).padding(.top, 8).padding(.bottom, 10)
                Text(detail?.title ?? ref.title).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 24)
                if let a = detail?.artists.joined(separator: ", "), !a.isEmpty {
                    Text(a).font(.system(size: 20)).foregroundStyle(.white.opacity(0.85))
                }
                let info = [aviKindHe(detail?.kind ?? ""), detail?.year ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !info.isEmpty { Text(info).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.65)) }
                HStack(spacing: 14) {
                    Button { stars.toggle(ref) } label: {
                        Image(systemName: stars.isStarred(ref) ? "checkmark" : "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 48, height: 48).background(Circle().fill(glass))
                    }.buttonStyle(.plain)
                    Button { if let d = detail, let f = d.tracks.first { m.play(f, in: d.tracks) } } label: {
                        Label("הפעלה", systemImage: "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(tint)
                            .frame(maxWidth: .infinity).frame(height: 48).background(Capsule().fill(Color.white))
                    }.buttonStyle(.aviPress)
                    Button { if let d = detail, !d.tracks.isEmpty { let s = d.tracks.shuffled(); m.play(s[0], in: s) } } label: {
                        Image(systemName: "shuffle").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 48, height: 48).background(Circle().fill(glass))
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
                if let d = detail {
                    ForEach(Array(d.tracks.enumerated()), id: \.element.id) { i, t in
                        VStack(spacing: 0) {
                            Rectangle().fill(Color.white.opacity(0.18)).frame(height: 0.5).padding(.leading, 16)
                            HStack(spacing: 10) {
                                HStack(spacing: 4) {   // G53b: Apple's "in library" dot, shown for songs he has starred/liked
                                    Text("\(i + 1)").font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
                                    Circle().fill(Color.white.opacity(m.isLiked(t) ? 0.75 : 0)).frame(width: 5, height: 5)
                                }.frame(width: 36)
                                Button { m.play(t, in: d.tracks) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.title).font(.system(size: 17)).foregroundStyle(m.current?.id == t.id ? Color.white : Color.white).fontWeight(m.current?.id == t.id ? .bold : .regular).lineLimit(1)
                                        if !t.artist.isEmpty, t.artist != (d.artists.first ?? "") {   // Apple: a subtitle only for a guest artist
                                            Text(t.artist).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                AviSongMenu(t: t) { Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.8)).frame(width: 36, height: 36) }
                            }.padding(.horizontal, 16).padding(.vertical, 8)
                        }
                    }.aviFadeIn()
                } else if failed {
                    Text("רשימת השירים לא זמינה כרגע").foregroundStyle(.white.opacity(0.7)).padding(.top, 20)
                } else { ProgressView().tint(.white).padding(.top, 20) }
            }
            .padding(.bottom, 110)
        }
        .background(tint.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.35), value: tint)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: URL(string: "https://music.youtube.com/playlist?list=\(ref.id)")!) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .aviTracksScroll(chrome)
        .task { if let c = await AviCoverColor.color(for: ref.thumb) { tint = c } }
        .task {
            AviVisits.shared.record(ref)
            for attempt in 0..<3 {
                if let d = await AviAPI.album(ref.id) {
                    detail = d
                    if ref.thumb == nil, let c = await AviCoverColor.color(for: d.tracks.first?.thumb) { tint = c }
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(1_000_000_000 * (attempt + 1)))
            }
            failed = true
        }
    }
}

/// Catalogue kind (any case: "Album", "single", "EP") to Hebrew. Unknown kinds show nothing rather than raw English.
func aviKindHe(_ kind: String) -> String {
    switch kind.lowercased() {
    case "album": return "אלבום"
    case "single": return "סינגל"
    case "ep": return "EP"
    default: return ""
    }
}
