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

// G60: the visible volume bar is our own AviThinBar (same look as the time bar: thin translucent capsule, no thumb, grows while touched).
// It drives the system volume through the UISlider inside a 1pt, almost transparent MPVolumeView (the usual approach; ESTIMATE, device only).
// It follows hardware-button changes through AVAudioSession.outputVolume.
final class AviVolumeModel: ObservableObject {
    @Published var value: Double = Double(AVAudioSession.sharedInstance().outputVolume)
    weak var slider: UISlider?
    private var obs: NSKeyValueObservation?
    init() {
        obs = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, c in
            DispatchQueue.main.async { if let v = c.newValue { self?.value = Double(v) } }
        }
    }
    func set(_ v: Double) {
        value = v
        slider?.setValue(Float(v), animated: false)
        slider?.sendActions(for: .valueChanged)
    }
}

struct AviHiddenVolume: UIViewRepresentable {
    let model: AviVolumeModel
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        v.showsRouteButton = false
        v.alpha = 0.011
        DispatchQueue.main.async { model.slider = v.subviews.compactMap { $0 as? UISlider }.first }
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        if model.slider == nil { model.slider = uiView.subviews.compactMap { $0 as? UISlider }.first }
    }
}

struct AviVolumeBar: View {
    @StateObject private var vol = AviVolumeModel()
    @State private var down = false
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(down ? 1 : 0.7))
            AviThinBar(value: vol.value, fill: .white, track: Color.white.opacity(0.28),
                       onScrub: { vol.set($0) }, onCommit: { vol.set($0) }, isDragging: $down)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(down ? 1 : 0.7))
        }
        .background { AviHiddenVolume(model: vol).frame(width: 1, height: 1) }
        .environment(\.layoutDirection, .leftToRight)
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
