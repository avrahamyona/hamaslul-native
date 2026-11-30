import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

// New palette (stage 1): white background, charcoal #1F2430, orange #F28C28.
// Token names are unchanged so existing views keep compiling:
// T.blue is now the orange accent, T.ink is charcoal, T.shab is charcoal.
enum T {
    static let charcoal = Color(hex: 0x1F2430)
    static let orange   = Color(hex: 0xF28C28)
    static let bg    = Color.white
    static let card  = Color.white
    static let ink   = charcoal
    static let mut   = Color(hex: 0x6B7280)   // charcoal tint for secondary text
    static let line  = Color(hex: 0xE5E7EB)   // charcoal tint hairline
    static let blue  = orange                  // accent (name kept for compatibility)
    static let shab  = charcoal                // Shabbat banner, white text
    static let amber = orange
    static let field = Color(hex: 0xF4F5F7)
    static let chip  = Color(hex: 0xFEF1E3)    // light orange tint
    // Tiles: orange tint, charcoal tint, orange tint ... no other hues.
    static let tileColors: [Color] = [
        Color(hex: 0xFEE6CC), Color(hex: 0xE4E6EB), Color(hex: 0xFEE6CC),
        Color(hex: 0xE4E6EB), Color(hex: 0xFEE6CC), Color(hex: 0xE4E6EB)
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
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(T.line))
            .shadow(color: T.ink.opacity(0.05), radius: 8, y: 4)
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
            // charcoal text on orange for contrast
            Text(label).font(.system(size: 20, weight: .bold))
                .foregroundStyle(T.charcoal)
                .frame(width: 38, height: 38)
        }
        .buttonStyle(.borderedProminent)
        .tint(T.orange)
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
