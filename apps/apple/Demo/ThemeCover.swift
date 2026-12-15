import SwiftUI

/// A real sample of the selected paper and controls, using the same vector
/// art as the notebook. Only tiles on screen are rendered.
struct ThemeCover: View {
  let look: StudioLook
  let selected: Bool
  var raised = false

  var body: some View {
    let shape = look.tile(17)
    VStack(alignment: .leading, spacing: 5) {
      HStack(alignment: .top) {
        Image(systemName: selected ? "checkmark" : look.badge)
          .font(.system(size: 13.5, weight: .semibold)).symbolRenderingMode(.hierarchical)
          .foregroundStyle(selected ? look.paper : look.accent)
          .frame(width: 25, height: 25)
          .background(selected ? look.accent : look.accent.opacity(0.12), in: look.tile(10))
        Spacer()
      }.frame(height: 34, alignment: .top)
      Text(look.name)
        .font(.system(size: 12.5, weight: .semibold, design: look.design))
        .allowsTightening(true).minimumScaleFactor(0.82).lineLimit(1)
        .padding(.top, 4)
    }
    .padding(10).frame(maxWidth: .infinity, minHeight: 81, alignment: .leading)
    .foregroundStyle(look.ink)
    .background(alignment: .topTrailing) {
      ThemeIllustration(look: look, tilt: raised ? 1 : 0)
        .frame(width: 92, height: 54).padding(.trailing, 1)
    }
    .background {
      if let preset = look.preset {
        PaperRuling(preset: preset).opacity(0.54)
      }
    }
    .background(look.paper)
    .clipShape(shape)
    .overlay { shape.strokeBorder(selected ? look.accent : (raised ? look.accent.opacity(0.6) : look.ink.opacity(0.15)),
                                  lineWidth: selected ? 2 : 0.9) }
    .contentShape(shape)
  }
}

struct ThemeButton: View {
  let theme: NoteTheme
  let selected: Bool
  let choose: () -> Void
  @State private var hovered = false
  @Environment(\.notebookReduceMotion) private var reduced
  var body: some View {
    let activeHover = hovered && !reduced
    let look = StudioLook(preset: theme)
    Button(action: choose) {
      ThemeCover(look: look, selected: selected, raised: activeHover)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Apply \(theme.rawValue) theme")
    .accessibilityAddTraits(selected ? .isSelected : [])
    .help("\(theme.design.face.rawValue) · \(theme.design.ruling.rawValue) · \(theme.design.measure.rawValue) page")
    .shadow(color: look.accent.opacity(activeHover ? 0.2 : 0), radius: 6, y: 3)
    .scaleEffect(activeHover ? 1.025 : 1)
    .onHover { hovered = $0 }
    .animation(reduced ? nil : .spring(duration: 0.27, bounce: 0.18), value: hovered)
    .animation(reduced ? nil : .easeOut(duration: 0.17), value: selected)
  }
}

struct ThemeStrip: View {
  let look: StudioLook
  var customStyle: VaultStyle? = nil
  @Environment(\.notebookReduceMotion) private var reduced
  @State private var up = false
  var body: some View {
    let shape = look.tile(20)
    HStack(spacing: 15) {
      Text(look.preset?.emblem ?? "📓").font(.system(size: 23)).frame(width: 45, height: 45)
        .background(look.accent.opacity(0.12), in: look.tile(19))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(look.name).font(.system(size: 24, weight: .semibold, design: customStyle?.readingFace.design ?? look.design)).lineLimit(1)
        HStack(spacing: 7) {
          if let customStyle {
            Text("\(customStyle.readingFace.rawValue)  ·  \(look.preset?.design.ruling.rawValue ?? "Plain")  ·  \(customStyle.spacing.rawValue)")
          } else if let style = look.preset?.design {
            Text("\(style.face.rawValue)  ·  \(style.ruling.rawValue)  ·  \(style.spacing.rawValue)")
          } else { Text("System  ·  Plain  ·  Standard") }
          ForEach(0..<3, id: \.self) { i in
            Circle().fill([customStyle?.effectiveAccent ?? look.accent, look.contrasting, look.ink][i]).frame(width: 10, height: 10)
              .accessibilityHidden(true)
          }
        }.font(.callout).lineLimit(1)
      }
      Spacer(minLength: 15)
    }
    .foregroundStyle(look.ink).padding(.horizontal, 18)
    .frame(maxWidth: .infinity, minHeight: 86)
    .background(alignment: .trailing) {
      ThemeIllustration(look: look, tilt: up && !reduced ? 1 : 0)
        .frame(width: 179).scaleEffect(up || reduced ? 1 : 0.85)
    }
    .background { if let preset = look.preset { PaperRuling(preset: preset) } }
    .background(look.paper)
    .clipShape(shape)
    .overlay { shape.strokeBorder(look.accent.opacity(0.22)) }
    .onAppear { withAnimation(reduced ? nil : .spring(duration: 0.40, bounce: 0.18)) { up = true } }
  }
}
