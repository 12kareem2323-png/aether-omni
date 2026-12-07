import SwiftUI
import AppKit

enum ChromePalette {
    static let surface = Color(nsColor: .windowBackgroundColor)
    static let control = Color(nsColor: .controlBackgroundColor)
    static let border = Color.primary.opacity(0.10)
    static func backdrop(_ scheme: ColorScheme) -> LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [Color(red: 0.10, green: 0.13, blue: 0.17), Color(red: 0.12, green: 0.17, blue: 0.19)]
            : [Color(red: 0.96, green: 0.98, blue: 1), Color(red: 0.91, green: 0.96, blue: 0.95)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
