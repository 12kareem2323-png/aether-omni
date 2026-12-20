import Foundation

/// Class notes have ordinary Markdown sections. Creating one never opens the microphone.
struct QuickClassPage {
  let filename: String
  let markdown: String

  init(subject: String, date: Date = .now) {
    let label = subject.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let short = date.formatted(.dateTime.day().month(.abbreviated))
    let title = label.isEmpty ? "Class · \(short)" : String(label.prefix(96))
    let clean = title.components(separatedBy: .init(charactersIn: "/\\:*?\"<>|").union(.controlCharacters))
      .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
    let stem = clean.isEmpty ? "Class" : clean
    var bounded = ""
    for character in stem {
      guard bounded.utf8.count + character.utf8.count <= 140 else { break }
      bounded.append(character)
    }
    let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    filename = "\(day) \(bounded.isEmpty ? "Class" : bounded)"
    markdown = """
      # \(title)

      \(date.formatted(date: .long, time: .shortened))

      ## Key ideas


      ## Questions


      ## Next actions

      - [ ] Review these notes

      """
  }
}
