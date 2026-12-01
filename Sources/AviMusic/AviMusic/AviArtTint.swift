import SwiftUI
import CoreImage

// G30: dominant-ish color of the cover (CIAreaAverage) for the player wash (Apple Music #35).
// Average, not a palette pick: an ESTIMATE of Apple's gradient. Falls back to a neutral red-brown.
@MainActor
final class AviArtTint: ObservableObject {
    @Published var color = Color(red: 0.47, green: 0.15, blue: 0.12)
    @Published var light = Color(white: 0.88)   // G63: tint mixed ~70% toward white - the adaptive accent (active pill fill, "ניקוי") on the dark queue. ESTIMATE.
    private var loadedId = ""
    func load(_ t: AviTrack) {
        guard t.id != loadedId else { return }
        loadedId = t.id
        Task {
            guard let (d, _) = try? await URLSession.shared.data(from: t.thumb),
                  let ui = UIImage(data: d), let ci = CIImage(image: ui) else { return }
            let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)])
            guard let out = f?.outputImage else { return }
            var px = [UInt8](repeating: 0, count: 4)
            CIContext().render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            guard self.loadedId == t.id else { return }
            withAnimation(.easeInOut(duration: 0.5)) {
                self.color = Color(red: Double(px[0]) / 255, green: Double(px[1]) / 255, blue: Double(px[2]) / 255)
                self.light = Color(red: Double(px[0]) / 255 * 0.3 + 0.7, green: Double(px[1]) / 255 * 0.3 + 0.7, blue: Double(px[2]) / 255 * 0.3 + 0.7)   // G63
            }
        }
    }
}
