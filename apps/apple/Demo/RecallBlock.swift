import SwiftUI

struct RecallBlock: Equatable {
  let question: String
  let answer: String

  init?(_ source: String) {
    let prefix = "<details><summary>", separator = "</summary>", suffix = "</details>"
    guard source.hasPrefix(prefix), source.hasSuffix(suffix),
          let split = source.range(of: separator),
          split.lowerBound >= source.index(source.startIndex, offsetBy: prefix.count),
          split.upperBound <= source.index(source.endIndex, offsetBy: -suffix.count) else { return nil }
    question = Self.decode(String(source[..<split.lowerBound].dropFirst(prefix.count)))
    answer = Self.decode(String(source[split.upperBound...].dropLast(suffix.count)))
  }

  private static func decode(_ s: String) -> String {
    s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&amp;", with: "&")
  }
  static func markdown(question: String, answer: String) -> String {
    func escape(_ s: String) -> String {
      s.components(separatedBy:.newlines).joined(separator:" ").replacingOccurrences(of:"&",with:"&amp;")
        .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    }
    return "<details><summary>\(escape(question))</summary>\(escape(answer))</details>"
  }
}

struct RecallRow: View {
  let block: RecallBlock
  let save: (String) -> Void
  @State private var editing = false
  @State private var question = ""
  @State private var answer = ""

  var body: some View {
    HStack(alignment: .top) {
      DisclosureGroup { Text(block.answer).textSelection(.enabled).padding(.vertical, 4) }
        label: { Text(block.question).fontWeight(.semibold) }
      Spacer()
      Button("Edit recall card", systemImage: "pencil") {
        question = block.question; answer = block.answer; editing = true
      }.labelStyle(.iconOnly).buttonStyle(.borderless)
    }.padding(10).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 9))
      .popover(isPresented: $editing) {
        VStack(alignment: .leading, spacing: 10) {
          TextField("Question", text: $question)
          TextField("Answer", text: $answer, axis: .vertical).lineLimit(2...5)
          HStack { Button("Cancel") { editing = false }; Spacer()
            Button("Save card") { save(RecallBlock.markdown(question: question, answer: answer)); editing = false }
              .keyboardShortcut(.defaultAction).disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }.padding(14).frame(width: 275)
      }
  }
}
