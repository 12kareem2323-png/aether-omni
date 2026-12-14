import SwiftUI

extension BlockKind {
  var tint: Color {
    switch self {
    case .text, .heading, .subheading: .indigo
    case .task, .bullet, .numbered, .example, .lab, .idea, .warning: .orange
    case .quote, .illustration, .flashcard, .recall, .compare, .revision, .question: .purple
    case .whiteboard, .importBoard, .diagram, .worked, .definition, .source, .table, .summary, .results, .stamp: .teal
    case .file, .browser, .formula, .link, .code, .divider, .plan, .today, .time: .blue
    }
  }
}

struct WritingSymbol: View {
  let symbol: String
  let tint: Color
  var size: CGFloat = 26
  @Environment(\.noteTheme) private var theme

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.53, weight: .semibold))
      .symbolRenderingMode(.hierarchical)
      .foregroundStyle(tint)
      .frame(width: size, height: size)
      .background(tint.opacity(0.13), in: StudioLook(preset: theme).tile(size * 0.38))
      .accessibilityHidden(true)
  }
}

struct NoteCheckStyle: ToggleStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.noteTheme) private var theme
  func makeBody(configuration: Configuration) -> some View {
    let look = StudioLook(preset: theme)
    Button { configuration.isOn.toggle() } label: {
      Image(systemName: look.taskOutline + (configuration.isOn ? ".fill" : ""))
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(configuration.isOn ? look.accent : .secondary)
        .overlay {
          if configuration.isOn {
            Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold))
              .foregroundStyle(look.paper)
          }
        }
        .modifier(TaskTick(checked: configuration.isOn))
        .frame(minWidth: 20, minHeight: 20)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isOn)
    .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox) }
  }
}

extension ParagraphStyle {
  var symbol: String {
    switch self {
    case .body: "text.alignleft"
    case .title, .subtitle, .heading: "textformat.size"
    case .bullet: "list.bullet"
    case .task: "checklist"
    case .numbered: "list.number"
    case .quote: "text.quote"
    }
  }
}
