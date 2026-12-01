import SwiftUI

// G36: shared Apple-Music-like metrics so new screens match (estimates from ref #20/#35/#41/#43/#49, not measurements).
enum AviTheme {
    static let pad: CGFloat = 20            // screen side padding
    static let shelfTitle = Font.system(size: 22, weight: .bold)
    static let largeTitle = Font.system(size: 34, weight: .bold)
    static let coverRadius: CGFloat = 8     // small art
    static let cardRadius: CGFloat = 14     // big cards
    static let placeholder = Color(.secondarySystemFill)   // replaces Color(white: 0.92), which glows white in dark mode
}
