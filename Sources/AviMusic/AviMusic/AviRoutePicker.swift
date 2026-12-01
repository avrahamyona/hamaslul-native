import SwiftUI
import AVKit

// G26: AirPlay/route picker for the player bottom row (Apple Music ref #35: the route button
// sits with lyrics/queue). AVRoutePickerView has no SwiftUI native equivalent; thin wrapper.
// Kept out of the KAT compile set (SwiftUI + AVKit).

struct AviRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = UIColor.secondaryLabel
        v.activeTintColor = UIColor(named: "AccentColor") ?? .systemRed
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
