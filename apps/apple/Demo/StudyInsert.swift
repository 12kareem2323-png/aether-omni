import SwiftUI

/// Only plain text and web links go in a citation. Escape Markdown syntax
/// from pasted titles so it cannot create extra links, images or task rows.
enum StudyMarkup {
  static func singleLine(_ value: String) -> String {
    value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
  private static func literal(_ value: String) -> String {
    let escape = "\\{}[]()*_~<>!\u{60}|"
    return singleLine(value).map { escape.contains($0) ? "\\" + String($0) : String($0) }.joined()
  }
  static func citation(_ label: String, address: String, quote: String) -> String? {
    let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.contains(where: \.isNewline), text.count <= 4096,
          let url = URLComponents(string: text),
          ["http", "https"].contains(url.scheme?.lowercased()),
          let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
          let absolute = url.url?.absoluteString else { return nil }
    let name = literal(label)
    let excerpt = literal(quote)
    return "> [\(name.isEmpty ? literal(host) : name)](<\(absolute)>)" + (excerpt.isEmpty ? "" : " — “\(excerpt)”")
  }

  static func formula(_ subject: TutorSubject, example: Bool) -> String {
    let lesson = subject.lesson
    let base = "> **\(lesson.title)** · \(lesson.formula)"
    return example ? base + "\n> **Example** — " + lesson.example : base
  }
}

struct StudyInsert: View {
  let kind: BlockKind
  let submit: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var title = ""
  @State private var address = ""
  @State private var detail = ""
  @State private var subject = TutorSubject.newton
  @State private var example = false
  @FocusState private var focus: Bool

  private var markup: String? {
    switch kind {
    case .formula: return StudyMarkup.formula(subject, example: example)
    case .source: return StudyMarkup.citation(title, address: address, quote: detail)
    case .flashcard:
      let front = StudyMarkup.singleLine(title), back = StudyMarkup.singleLine(detail)
      guard !front.isEmpty, !back.isEmpty else { return nil }
      return RecallBlock.markdown(question: front, answer: back)
    default: return nil
    }
  }

  var body: some View {
    let look = StudioLook(preset: theme)
    VStack(alignment: .leading, spacing: 15) {
      Label(kind.rawValue, systemImage: kind.symbol)
        .font(.system(.title2, design: look.design, weight: .semibold))
      switch kind {
      case .formula:
        Picker("Choose a law", selection: $subject) {
          ForEach(TutorSubject.allCases) { Text($0.lesson.title).tag($0) }
        }
        VStack(alignment: .leading, spacing: 8) {
          Text(subject.lesson.formula).font(.system(size: 28, weight: .medium, design: .serif))
            .foregroundStyle(look.accent)
          Text(example ? subject.lesson.example : subject.lesson.explanation).font(.body)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
        .padding(15).background(look.paper, in: RoundedRectangle(cornerRadius: look.radius * 0.7))
        .id(subject).transition(reduced ? .identity : .opacity)
        Toggle("Include a worked example", isOn: $example)
      case .source:
        TextField("https://…", text: $address).focused($focus).accessibilityLabel("Source address")
        TextField("Title (optional)", text: $title)
        TextField("Quotation (optional)", text: $detail, axis: .vertical).lineLimit(2...6)
        if !address.isEmpty && markup == nil {
          Text("Use a web address beginning with https:// or http://, without account details.")
            .foregroundStyle(.secondary)
        }
      default:
        TextField("Question", text: $title).focused($focus)
        TextField("Answer", text: $detail, axis: .vertical).lineLimit(2...6)
        Text("Open this card in the note, or choose Quiz me in the tutor to practise it.")
          .font(.callout).foregroundStyle(.secondary)
      }
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Insert \(kind.rawValue.lowercased())") {
          if let markup { submit(markup); dismiss() }
        }.keyboardShortcut(.defaultAction).disabled(markup == nil)
          .buttonStyle(StudioActionStyle(prominent: true))
      }
    }.padding(22).frame(width: 410)
      .background { WorkspaceBackdrop() }
      .textFieldStyle(.roundedBorder)
      .animation(reduced ? nil : .easeInOut(duration: 0.18), value: subject)
      .onAppear { if kind != .formula { focus = true } }
  }
}
