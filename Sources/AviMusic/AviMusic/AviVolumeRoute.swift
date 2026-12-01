import SwiftUI
import AVFoundation
import MediaPlayer

// G38: the two Apple Music player pieces G30 left out (ref #35/#49): a system volume bar with speaker glyphs, and the
// current output route name under the route button. Uncompiled; both need a real device (the simulator has no volume/route).
// Both use real system sources. The "Lossless" badge line stays out: the app has no audio-quality metadata.

struct AviSystemVolume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.showsRouteButton = false      // the route picker already sits in the bottom row
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

struct AviVolumeBar: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.system(size: 12))
            AviSystemVolume().frame(height: 30)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 12))
        }.environment(\.layoutDirection, .leftToRight)
    }
}

final class AviRouteName: ObservableObject {
    @Published var name = ""
    private var obs: NSObjectProtocol?
    init() {
        refresh()
        obs = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }
    deinit { if let o = obs { NotificationCenter.default.removeObserver(o) } }
    func refresh() {
        let out = AVAudioSession.sharedInstance().currentRoute.outputs.first
        // Built-in speaker/receiver names are generic; show only a named external route like Apple does.
        if let o = out, o.portType != .builtInSpeaker, o.portType != .builtInReceiver { name = o.portName } else { name = "" }
    }
}
