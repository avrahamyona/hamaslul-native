import SwiftUI

// G33b: Apple-Music-style artist header (mock preview-artist-dark/light.png, ref #35 0:12). Uncompiled.
// Full-width photo fading into the page background, name overlaid large, round play button.
// Caveat: the artist image source is an avatar, so a full-bleed crop can look soft; the gradient hides the edge.
struct AviArtistHeader: View {
    let imageURL: URL?
    let name: String
    var onPlay: (() -> Void)?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // G39 §16: stretchy header — pulling down stretches the photo (parallax).
            GeometryReader { g in
                let minY = g.frame(in: .global).minY
                ZStack(alignment: .bottom) {
                    AsyncImage(url: imageURL) { ph in
                        switch ph {
                        case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
                        default: Color(.secondarySystemFill)
                        }
                    }
                    .frame(width: g.size.width, height: 380 + max(0, minY)).clipped()
                    LinearGradient(colors: [.clear, Color(.systemBackground)], startPoint: .init(x: 0.5, y: 0.45), endPoint: .bottom)
                        .frame(height: 380 + max(0, minY))
                }.offset(y: min(0, -minY))
            }
            .frame(height: 380).clipped()
            VStack(alignment: .leading, spacing: 10) {
                Text(name).font(.system(size: 34, weight: .bold)).lineLimit(2)
                if let onPlay {
                    Button(action: onPlay) {
                        Image(systemName: "play.fill").font(.system(size: 20, weight: .bold))
                            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(scheme == .dark ? Color.white : aviRed))
                    }.buttonStyle(.aviPress)
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }
        .frame(height: 380)
    }
}
