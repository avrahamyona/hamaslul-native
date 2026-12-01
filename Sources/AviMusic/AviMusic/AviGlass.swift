import SwiftUI

// G57: liquid glass for custom pop-ups (iOS 26+). Older iOS keeps the material. Uncompiled.
extension View {
    @ViewBuilder func aviGlass(cornerRadius: CGFloat = 16) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}
