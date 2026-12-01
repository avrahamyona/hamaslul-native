import SwiftUI

// G39: Apple-Music-style motion. Deployment target is iOS 17 (project.yml), so iOS 18/26 features are availability-gated
// with an iOS 17 fallback. Every animation respects Reduce Motion. Uncompiled; durations/springs are ESTIMATES
// from Apple Music/iOS behavior, not measured from the reference videos (those are frame sheets, not motion).

// ---- Shared chrome state: tab bar + mini-player react to scrolling (Apple Music: bar collapses on scroll down,
// returns on scroll up; mini-player stays floating and drops to the bottom edge while the bar is collapsed).
final class AviChromeState: ObservableObject {
    @Published var minimized = false
    private var lastY: CGFloat = 0
    func scrolled(to y: CGFloat) {            // y = content offset, grows when scrolling down
        let dy = y - lastY
        if y < 24 { if minimized { minimized = false } }
        else if dy > 10 { if !minimized { minimized = true } }
        else if dy < -10 { if minimized { minimized = false } }
        if abs(dy) > 10 || y < 24 { lastY = y }
    }
}

private struct AviScrollKey: PreferenceKey { static var defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() } }

extension View {
    /// Put on a ScrollView (Home, New, Search, artist/album pages). Lists are not tracked (no content-offset hook before iOS 18).
    func aviTracksScroll(_ chrome: AviChromeState) -> some View {
        self.coordinateSpace(name: "aviscroll")
            .onPreferenceChange(AviScrollKey.self) { chrome.scrolled(to: -$0) }
    }
}
/// Put as the FIRST child inside the ScrollView's content VStack (reports the content's top offset).
struct AviScrollProbe: View {
    var body: some View {
        GeometryReader { g in Color.clear.preference(key: AviScrollKey.self, value: g.frame(in: .named("aviscroll")).minY) }
            .frame(height: 0)
    }
}

// ---- Press state: Apple Music shrinks art, cards and tiles slightly while pressed.
struct AviPressStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == AviPressStyle { static var aviPress: AviPressStyle { AviPressStyle() } }

// ---- Gentle entrance for shelves/grids once content is there.
struct AviFadeIn: ViewModifier {
    var delay: Double = 0
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content.opacity(shown || reduce ? 1 : 0).offset(y: shown || reduce ? 0 : 10)
            .onAppear { withAnimation(.easeOut(duration: 0.35).delay(delay)) { shown = true } }
    }
}
extension View { func aviFadeIn(_ delay: Double = 0) -> some View { modifier(AviFadeIn(delay: delay)) } }

// ---- Star: short bounce when toggled (iOS 17 symbolEffect).
struct AviStarIcon: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "star.fill" : "star")
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: on)
    }
}

// ---- Mini-player -> full player: zoom transition on iOS 18+, normal sheet on iOS 17.
extension View {
    @ViewBuilder func aviZoomSource(id: String, in ns: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { self.matchedTransitionSource(id: id, in: ns) } else { self }
    }
    @ViewBuilder func aviZoomDestination(id: String, in ns: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { self.navigationTransition(.zoom(sourceID: id, in: ns)) } else { self }
    }
}

// ---- G61: card-to-page zoom (Apple home OBSERVED s_e2 7-11: the tapped card becomes the page's cover,
// the rest of home dims away; back shrinks into the card). The namespace travels in the environment so every
// row in the home stack joins without plumbing; stacks that never set it (search, new, library) keep the plain push.
private struct AviZoomNSKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    var aviZoomNS: Namespace.ID? { get { self[AviZoomNSKey.self] } set { self[AviZoomNSKey.self] = newValue } }
}
private struct AviZoomSourceMod: ViewModifier {
    let id: String
    @Environment(\.aviZoomNS) private var ns
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let ns { content.matchedTransitionSource(id: id, in: ns) } else { content }
    }
}
private struct AviZoomDestMod: ViewModifier {
    let id: String
    @Environment(\.aviZoomNS) private var ns
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let ns { content.navigationTransition(.zoom(sourceID: id, in: ns)) } else { content }
    }
}
extension View {
    func aviZoomSource(id: String) -> some View { modifier(AviZoomSourceMod(id: id)) }
    func aviZoomDestination(id: String) -> some View { modifier(AviZoomDestMod(id: id)) }
}

// ---- G62 (user 00:08): living card backgrounds, OBSERVED in Apple's home/search (dd1aa16e still-runs):
// photo cards pan/zoom slowly (Ken Burns, ~20 s there-and-back); mix cards' gradient blobs drift (see AviBigCard).
// Transform-only (scale/offset), so it is cheap; fully off under Reduce Motion.
struct AviDrift: ViewModifier {
    var active: Bool
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content
            .scaleEffect(drift && active && !reduce ? 1.08 : 1.0)
            .offset(x: drift && active && !reduce ? 6 : -6, y: drift && active && !reduce ? 3 : -3)
            .animation(.easeInOut(duration: 20).repeatForever(autoreverses: true), value: drift)
            .onAppear { drift = true }
    }
}
extension View { func aviDrift(active: Bool = true) -> some View { modifier(AviDrift(active: active)) } }

// ---- G61: mini-player -> full player on the iOS 26 fullScreenCover path. A cover has no zoom-transition API,
// so the mini art's global frame is reported here and the player itself grows out of it (approximation, ESTIMATE).
struct AviMiniArtKey: PreferenceKey { static var defaultValue: CGRect = .zero; static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() } }
@MainActor final class AviZoomBridge: ObservableObject {
    static let shared = AviZoomBridge()
    @Published var miniArt: CGRect = .zero
}
