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

/// A dynamic NSColor is a provider, not a lightweight literal. Share four
/// providers per theme across all visible rows instead of allocating them in body.
private struct ThemeTones: Sendable {
  let paper, ink, accent, detail: Color
  init(_ design: NoteTheme.Design) {
    paper = NotebookPalette.color(design.lightPaper, design.darkPaper)
    ink = NotebookPalette.color(design.lightInk, design.darkInk)
    accent = NotebookPalette.color(design.lightAccent, design.darkAccent)
    detail = NotebookPalette.color(design.lightDetail, design.darkDetail)
  }
}

extension NoteTheme {
  private static let palettes = Dictionary(uniqueKeysWithValues: allCases.map { ($0, ThemeTones($0.design)) })
  var paper: Color { Self.palettes[self]?.paper ?? NotebookPalette.paper }
  var ink: Color { Self.palettes[self]?.ink ?? NotebookPalette.ink }
  var accent: Color { Self.palettes[self]?.accent ?? NotebookPalette.accent }
  var detail: Color { Self.palettes[self]?.detail ?? NotebookPalette.accent }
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
    let ruling = preset.design.ruling
    if ruling != .plain && contrast != .increased {
      Canvas { context, size in
        guard size.width > 1, size.height > 1 else { return }
        // Paint the viewport only. Never generate a texture as tall as the note.
        let w = size.width, h = size.height
        let grid = preset.accent, detail = preset.detail
        var path = Path()
        func line(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat) {
          path.move(to: CGPoint(x: a, y: b)); path.addLine(to: CGPoint(x: x, y: y))
        }
        switch ruling {
        case .plain: break
        case .margin:
          for x in [min(w / 12, 28), min(w / 12, 28) + 4] { line(x, 0, x, h) }
          context.stroke(path, with: .color(detail.opacity(0.24)), lineWidth: 0.7)
          return
        case .stars:
          // Deterministic sky. Star locations stay fixed on window resize.
          for j in 0...Int(h / 51) {
            for i in 0...Int(w / 51) {
              let k = (i * 257 + j * 113 + i * j * 89) % 107
              let x = CGFloat(i * 51 + (k * k + 9) % 47), y = CGFloat(j * 51 + (13 * k) % 51)
              let arm: CGFloat = k.isMultiple(of: 8) ? 2.3 : 0.65
              line(x - arm, y, x + arm, y); line(x, y - arm, x, y + arm)
            }
          }
          context.stroke(path, with: .color(detail.opacity(0.32)), lineWidth: 0.85)
          return
        case .isometric:
          let slope: CGFloat = 0.577350269
          for y in stride(from: -ceil(w * slope / 26) * 26, through: h + w * slope, by: 26) {
            line(0, y, w, y + w * slope)
            line(0, y, w, y - w * slope)
          }
          for x in stride(from: CGFloat(0), to: w, by: 13 / slope) { line(x, 0, x, h) }
        case .staff:
          for y in stride(from: CGFloat(38), to: h, by: 121) {
            for j in 0..<5 { let v = y + CGFloat(j * 7); line(0, v, w, v) }
          }
        case .crosses, .dots:
          let step: CGFloat = ruling == .dots ? 19 : 27
          for y in stride(from: step, to: h, by: step) {
            for x in stride(from: step, to: w, by: step) {
              if ruling == .crosses {
                line(x - 2.4, y, x + 2.4, y); line(x, y - 2.4, x, y + 2.4)
              } else { path.addEllipse(in: CGRect(x: x, y: y, width: 1.3, height: 1.3)) }
            }
          }
          if ruling == .dots { context.fill(path, with: .color(grid.opacity(0.22))); return }
        case .ruled, .grid:
          let step: CGFloat = ruling == .ruled ? 26 : 20
          for y in stride(from: step, to: h, by: step) { line(0, y, w, y) }
          if ruling == .grid {
            for x in stride(from: step, to: w, by: step) { line(x, 0, x, h) }
          }
        }
        let strength = ruling == .crosses ? 0.21 : ruling == .isometric ? 0.085 : 0.115
        context.stroke(path, with: .color(grid.opacity(strength)), lineWidth: 0.65)
      }.accessibilityHidden(true).allowsHitTesting(false)
    }
  }
}

extension StudioLook {
  /// Keep identity across different sizes, including compact controls.
  func tile(_ unit: CGFloat = 16) -> UnevenRoundedRectangle {
    let corners: (CGFloat, CGFloat, CGFloat, CGFloat)
    switch preset?.design.shape {
    case .book: corners = (0.30, 0.30, 0.90, 0.90)
    case .facet: corners = (0.7, 0.25, 0.7, 0.25)
    case .pebble: corners = (1.3, 0.75, 1.3, 0.72)
    case .cut: corners = (0.32, 0.32, 0.32, 0.32)
    case .arch: corners = (1.15, 0.45, 0.45, 1.15)
    case .soft, nil: corners = (1, 1, 1, 1)
    }
    return UnevenRoundedRectangle(topLeadingRadius: unit * corners.0, bottomLeadingRadius: unit * corners.1,
                                  bottomTrailingRadius: unit * corners.2, topTrailingRadius: unit * corners.3,
                                  style: .continuous)
  }

  var controlDesign: Font.Design {
    switch preset?.design.shape {
    case .cut: preset?.design.face == .mono ? .monospaced : .default
    case .book, .facet: .default
    default: .rounded
    }
  }
  var taskOutline: String {
    switch preset?.design.shape {
    case .cut: "square"
    case .book: "square"
    case .pebble: "seal"
    case .facet: "hexagon"
    case .arch: "diamond"
    case .soft, nil: "circle"
    }
  }
}
