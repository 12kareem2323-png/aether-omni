import SwiftUI

enum NotebookPalette {
  static func color(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      let code = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
      return NSColor(srgbRed: CGFloat((code >> 16) & 255) / 255,
                     green: CGFloat((code >> 8) & 255) / 255,
                     blue: CGFloat(code & 255) / 255, alpha: 1)
    })
  }
  static let paper = color(0xFDFDFE, 0x191B24)
  static let ink = color(0x202334, 0xF0F1F9)
  static let accent = color(0x5146B5, 0xB7B4FF)
  static let chrome = color(0xEDF0FA, 0x171923)
}

extension NoteTheme {
  var paper: Color { NotebookPalette.color(design.lightPaper, design.darkPaper) }
  var ink: Color { NotebookPalette.color(design.lightInk, design.darkInk) }
  var accent: Color { NotebookPalette.color(design.lightAccent, design.darkAccent) }
  var typeface: PageTypeface {
    switch design.face { case .sans: .system; case .serif: .serif; case .mono: .mono; case .round: .round }
  }
}

private struct NoteThemeKey: EnvironmentKey { static let defaultValue: NoteTheme? = nil }
extension EnvironmentValues {
  var noteTheme: NoteTheme? {
    get { self[NoteThemeKey.self] }
    set { self[NoteThemeKey.self] = newValue }
  }
}
extension VaultStyle {
  var effectiveAccent: Color { accent == .system ? theme?.accent ?? NotebookPalette.accent : accent.color }
}

struct PaperRuling: View {
  let preset: NoteTheme
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    if preset.design.ruling != .plain, contrast != .increased {
      Canvas { context, size in
        let step: CGFloat = preset.design.ruling == .ruled ? 26 : 19
        var path = Path()
        for y in stride(from: step, to: size.height, by: step) {
          if preset.design.ruling == .dots {
            for x in stride(from: step, to: size.width, by: step) {
              path.addEllipse(in: CGRect(x: x, y: y, width: 1.3, height: 1.3))
            }
          } else {
            path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
          }
        }
        if preset.design.ruling == .grid {
          for x in stride(from: step, to: size.width, by: step) {
            path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height))
          }
        }
        if preset.design.ruling == .dots { context.fill(path, with: .color(preset.accent.opacity(0.22))) }
        else { context.stroke(path, with: .color(preset.accent.opacity(0.11)), lineWidth: 0.6) }
      }.accessibilityHidden(true).allowsHitTesting(false)
    }
  }
}
