import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

enum T {
    static let bg    = Color(hex: 0xf5f7fb)
    static let card  = Color.white
    static let ink   = Color(hex: 0x12304f)
    static let mut   = Color(hex: 0x5b6b7c)
    static let line  = Color(hex: 0xe6ebf2)
    static let blue  = Color(hex: 0x2f7be0)
    static let shab  = Color(hex: 0xf28c1b)
    static let amber = Color(hex: 0xf2b84b)
    static let field = Color(hex: 0xf5f7fb)
    static let tileColors: [Color] = [
        Color(hex: 0xddeeff), Color(hex: 0xe1f3e6), Color(hex: 0xfff0dc),
        Color(hex: 0xf1e6fb), Color(hex: 0xffe4e4), Color(hex: 0xe8eaf0)
    ]
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: T.ink.opacity(0.06), radius: 1, y: 1)
            .shadow(color: T.ink.opacity(0.05), radius: 9, y: 6)
            .padding(.horizontal, 16)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 18, weight: .heavy)).foregroundStyle(T.ink)
    }
}

struct StepperButton: View {
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label).font(.system(size: 20, weight: .bold))
                .frame(width: 38, height: 38)
        }
        .buttonStyle(.borderedProminent)
        .tint(T.blue)
        .clipShape(Circle())
        .buttonBorderShape(.circle)
    }
}

// MARK: - Keyboard dismissal (tap outside / scroll)
extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
    }
    func dismissKeyboardOnTap() -> some View {
        self.simultaneousGesture(TapGesture().onEnded { hideKeyboard() })
    }
}

extension View {
    func fieldStyle() -> some View {
        self.padding(11)
            .background(T.field)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(T.line))
    }
}
