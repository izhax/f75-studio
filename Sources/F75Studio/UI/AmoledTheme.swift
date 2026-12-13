import SwiftUI
import AppKit

/// Window colors that follow the system appearance.
/// Dark mode is true black (AMOLED); light mode keeps the standard macOS colors.
extension Theme {
    private static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    /// Window, sidebar and list backgrounds.
    static let background = adaptive(dark: .black, light: .windowBackgroundColor)
    /// Cards and panels that sit on the background.
    static let surface = adaptive(dark: NSColor(white: 0.055, alpha: 1), light: .controlBackgroundColor)
    /// Hairline borders around surfaces.
    static let hairline = adaptive(dark: NSColor(white: 1, alpha: 0.08), light: NSColor(white: 0, alpha: 0.06))
}

extension View {
    /// Lists and forms draw their own grey background by default; this lets the AMOLED one show.
    func amoledScrollBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.background)
    }
}
