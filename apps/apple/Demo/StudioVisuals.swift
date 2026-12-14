import SwiftUI

/// One theme defines the entire window. Keep the identifiers of older presets
/// so users keep their existing vault, per-page typography and accent choices.
enum StudioMotif { case orbit, ridge, water, blossom, drafting, sunset }

struct StudioLook {
  let preset: NoteTheme?
  var name: String { preset?.rawValue ?? "Aether" }
  var paper: Color { preset?.paper ?? NotebookPalette.paper }
  var ink: Color { preset?.ink ?? NotebookPalette.ink }
  var accent: Color { preset?.accent ?? NotebookPalette.accent }
  var design: Font.Design { preset?.typeface.design ?? .rounded }
  var radius: CGFloat {
    switch motif { case .water, .blossom: 26; case .drafting: 15; case .ridge, .sunset: 20; case .orbit: 23 }
  }

  var motif: StudioMotif {
    switch preset {
    case .alpine, .field, .herbarium, .nord, .fjord: .ridge
    case .marine, .glacier, .slate, .coral: .water
    case .sakura, .koi, .lavender, .mulberry, .citrus: .blossom
    case .blueprint, .drafting, .graphite, .terminal, .brass, .arcade: .drafting
    case .letterpress, .espresso, .dusk, .manuscript, .desert, .zine: .sunset
    default: .orbit
    }
  }

  var badge: String {
    switch preset {
    case .halo: "circle.hexagongrid.fill"; case .dusk: "sunset.fill"; case .fjord: "sparkles"
    case .koi: "fish.fill"; case .observatory: "moon.stars.fill"; case .herbarium: "leaf.fill"
    case .drafting: "ruler.fill"; case .zine: "pencil.and.outline"; case .manuscript: "scroll.fill"
    case .blueprint: "square.grid.3x3.fill"; case .field: "binoculars.fill"; case .graphite: "pencil.tip"
    case .sakura: "camera.macro"; case .marine: "sailboat.fill"; case .espresso: "cup.and.saucer.fill"
    case .nord: "snowflake"; case .arcade: "gamecontroller.fill"; case .citrus: "sun.max.fill"
    case .mulberry: "tree.fill"; case .desert: "sun.haze.fill"; case .alpine: "mountain.2.fill"
    case .letterpress: "newspaper.fill"; case .terminal: "terminal.fill"; case .lavender: "wind"
    case .coral: "water.waves"; case .slate: "square.stack.3d.up.fill"; case .brass: "music.note"
    case .glacier: "drop.fill"; case nil: "scribble.variable"
    }
  }

  /// Accent pairs for figures, sidebars and the study map are independent of
  /// the document ink. Dark text on a light pastel button stays legible.
  var contrasting: Color {
    switch motif {
    case .ridge: NotebookPalette.color(0x3B5588, 0xA3C4FF)
    case .water: NotebookPalette.color(0x3E5295, 0xB5B3FF)
    case .blossom: NotebookPalette.color(0x0D6D5D, 0x8AE5C7)
    case .drafting: NotebookPalette.color(0xA04113, 0xFFBC81)
    case .sunset: NotebookPalette.color(0x774972, 0xEBA3D4)
    case .orbit: NotebookPalette.color(0x006B6E, 0x62E1DA)
    }
  }

  /// Keep universal glyphs (search, microphone, delete) intact. Theme symbols
  /// with the same meaning instead of making people relearn basic actions.
  func icon(_ base: String) -> String {
    switch (base, motif) {
    case ("books.vertical", .ridge): "book.closed.fill"
    case ("books.vertical", .water): "square.stack.fill"
    case ("books.vertical", .blossom): "book.pages.fill"
    case ("books.vertical", .drafting): "square.grid.2x2.fill"
    case ("books.vertical", .sunset): "books.vertical.fill"
    case ("books.vertical", .orbit): "square.stack.3d.up.fill"
    case ("folder.fill", .ridge), ("folder.fill", .sunset): "folder"
    case ("folder.fill", .blossom): "folder.fill"
    case ("folder.fill", .drafting): "tray.full.fill"
    case ("doc.text", .ridge), ("doc.text", .blossom): "book.pages"
    case ("doc.text", .drafting): "doc.plaintext"
    case ("doc.text", .sunset): "note.text"
    case ("doc.text", .water): "text.page"
    case ("checklist", .drafting): "checkmark.square"
    case ("checklist", .blossom), ("checklist", .orbit): "checkmark.circle"
    case ("square.and.pencil", .sunset), ("square.and.pencil", .ridge): "pencil.and.scribble"
    case ("sparkles", .drafting): "brain"
    case ("sparkles", .ridge): "lightbulb.fill"
    case ("sparkles", .sunset): "graduationcap.fill"
    case ("point.3.connected.trianglepath.dotted", .ridge): "point.3.filled.connected.trianglepath.dotted"
    case ("point.3.connected.trianglepath.dotted", .water): "circle.hexagongrid"
    case ("calendar", .sunset): "calendar.day.timeline.left"
    default: base
    }
  }
}

extension VaultStyle { var look: StudioLook { StudioLook(preset: theme) } }

struct StudioSurface: ViewModifier {
  let radius: CGFloat
  var tint: Color? = nil
  var solid = false
  @Environment(\.accessibilityReduceTransparency) private var reduced
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.colorScheme) private var scheme
  @Environment(\.noteTheme) private var theme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let high = contrast == .increased
    let dark = scheme == .dark
    let paper = theme?.paper ?? NotebookPalette.paper
    let glaze = tint ?? (theme?.accent ?? NotebookPalette.accent)
    return content.background {
      if reduced || high || solid {
        shape.fill(paper)
      } else {
        shape.fill(.ultraThinMaterial)
          .overlay { shape.fill(paper.opacity(dark ? 0.36 : 0.56)) }
          .overlay { shape.fill(LinearGradient(colors: [glaze.opacity(dark ? 0.095 : 0.05), .clear],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)) }
      }
    }.overlay {
      shape.strokeBorder(LinearGradient(colors: [
        .white.opacity(dark ? 0.25 : 0.92), (high ? Color.primary : glaze).opacity(high ? 0.6 : 0.14),
        .white.opacity(dark ? 0.09 : 0.4)
      ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: high ? 1.4 : 0.85)
      .allowsHitTesting(false)
    }.shadow(color: .black.opacity(high ? 0 : dark ? 0.12 : 0.055), radius: 12, y: 5)
  }
}

struct StudioActionStyle: ButtonStyle {
  var prominent = false
  var small = false
  func makeBody(configuration: Configuration) -> some View {
    Surface(configuration: configuration, prominent: prominent, small: small)
  }

  private struct Surface: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    let small: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.noteTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    var body: some View {
      let look = StudioLook(preset: theme)
      let accent = look.accent
      let fill = scheme == .dark ? Color(red: 0.07, green: 0.075, blue: 0.125) : Color.white
      return configuration.label
        .font(.system(size: small ? 12 : 13, weight: .semibold, design: .rounded))
        .foregroundStyle(prominent ? fill : look.ink)
        .padding(.vertical, small ? 6 : 9).padding(.horizontal, small ? 10 : 15)
        .contentShape(Capsule())
        .background {
          if prominent {
            Capsule().fill(accent.gradient)
              .overlay { Capsule().strokeBorder(.white.opacity(0.23)) }
              .shadow(color: accent.opacity(hovered ? 0.23 : 0.10), radius: 8, y: 3)
          } else {
            Capsule().fill(accent.opacity(hovered ? 0.19 : 0.095))
              .overlay { Capsule().strokeBorder(accent.opacity(hovered ? 0.36 : 0.17)) }
          }
        }
        .opacity(enabled ? 1 : 0.46)
        .scaleEffect(reduced ? 1 : configuration.isPressed ? 0.956 : hovered ? 1.025 : 1)
        .onHover { hovered = $0 }
        .animation(reduced ? nil : .spring(duration: 0.24, bounce: 0.24), value: hovered)
        .animation(reduced ? nil : .spring(duration: 0.19, bounce: 0.14), value: configuration.isPressed)
    }
  }
}

struct StudioTabs<Item: Hashable>: View {
  let items: [Item]
  @Binding var selected: Item
  let title: (Item) -> String
  var size: CGFloat = 12
  var symbol: ((Item) -> String)? = nil
  @Namespace private var spring
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.noteTheme) private var theme
  var body: some View {
    let look = StudioLook(preset: theme)
    HStack(spacing: 2) {
      ForEach(items, id: \.self) { item in
        let active = item == selected
        Button {
          withAnimation(reduced ? nil : .spring(duration: 0.28, bounce: 0.14)) { selected = item }
        } label: {
          Group {
            if let symbol {
              Image(systemName: symbol(item)).accessibilityLabel(title(item))
            } else {
              Text(title(item))
            }
          }.font(.system(size: size, weight: active ? .semibold : .medium, design: .rounded))
            .foregroundStyle(look.ink.opacity(active ? 1 : 0.71)).lineLimit(1).minimumScaleFactor(0.85)
            .padding(.vertical, 7).frame(maxWidth: .infinity)
            .background {
              if active {
                Capsule().fill(look.accent.opacity(0.23))
                  .overlay { Capsule().strokeBorder(look.accent.opacity(0.35)) }
                  .matchedGeometryEffect(id: "current", in: spring)
              }
            }
            .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
          .help(title(item))
      }
    }.padding(3).background(.primary.opacity(0.06), in: Capsule())
  }
}

struct StudioNavLabel: LabelStyle {
  let look: StudioLook
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 9) {
      configuration.icon.symbolRenderingMode(.hierarchical)
        .font(.system(size: 15, weight: .medium)).foregroundStyle(look.accent).frame(width: 21)
      configuration.title.foregroundStyle(look.ink).lineLimit(1)
    }.frame(minHeight: 26, alignment: .leading)
  }
}
