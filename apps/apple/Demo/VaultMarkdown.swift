import Foundation

struct WikiLink: Equatable, Sendable {
  let target: String
  let anchor: String?
  let label: String
  let embedded: Bool

  fileprivate init(relativePath: String) {
    target = relativePath
    anchor = nil
    label = relativePath
    embedded = false
  }

  init(_ value: String, embedded: Bool = false) {
    let alias = value.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    let reference = alias[0].split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
    target = String(reference[0]).trimmingCharacters(in: .whitespaces)
    anchor = reference.count == 2 ? String(reference[1]).trimmingCharacters(in: .whitespaces) : nil
    label =
      alias.count == 2 && !alias[1].isEmpty
      ? String(alias[1]) : (target.isEmpty ? anchor ?? value : target)
    self.embedded = embedded
  }

  // Consume inline code spans first, so literal examples stay literal.
  private static var tokens: Regex<(Substring, Substring?, Substring?)> {
    /(?:`+[^`]*`+|(!?)\[\[([^\[\]\r\n]+)\]\])/
  }

  static func references(in line: String) -> [WikiLink] {
    line.matches(of: tokens).compactMap { match in
      guard let value = match.output.2, !escaped(match.range.lowerBound, in: line) else {
        return nil
      }
      return WikiLink(String(value), embedded: match.output.1 == "!")
    }
  }

  private static func escaped(_ offset: String.Index, in line: String) -> Bool {
    !line[..<offset].reversed().prefix(while: { $0 == "\\" }).count.isMultiple(of: 2)
  }

  static func preview(_ line: String) -> String {
    var result = line
    for match in line.matches(of: tokens).reversed() {
      guard let value = match.output.2, !escaped(match.range.lowerBound, in: line),
        let range = Range(NSRange(match.range, in: line), in: result)
      else { continue }
      let link = WikiLink(String(value), embedded: match.output.1 == "!")
      var address = URLComponents()
      address.scheme = "aether-note"
      address.host = "open"
      address.queryItems = [
        URLQueryItem(name: "target", value: link.target),
        URLQueryItem(name: "anchor", value: link.anchor),
      ]
      let linkLabel = link.label.replacingOccurrences(of: "[", with: "\\[")
        .replacingOccurrences(of: "]", with: "\\]")
      if let href = address.url?.absoluteString {
        result.replaceSubrange(range, with: "[\(linkLabel)](<\(href)>)")
      }
    }
    return result
  }

}

struct WikiLinkIndex {
  let vault: URL
  private let paths: [String: [NoteFile]]
  private let names: [String: [NoteFile]]

  init(vault: URL, notes: [NoteFile]) {
    self.vault = NoteFiles.canonical(vault)
    paths = Dictionary(grouping: notes) { Self.key($0.url.standardizedFileURL.path) }
    names = Dictionary(grouping: notes) {
      Self.key($0.url.deletingPathExtension().lastPathComponent)
    }
  }

  func resolve(_ reference: String, from source: URL) -> URL? {
    if reference.isEmpty { return source }
    let path =
      (reference as NSString).pathExtension.lowercased() == "md"
      ? String(reference.dropLast(3)) : reference
    let relative = path.hasPrefix("./") || path.hasPrefix("../")
    let value = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    if relative || value.contains("/") || path.hasPrefix("/") {
      let base = relative ? NoteFiles.canonical(source.deletingLastPathComponent()) : vault
      let expected = base.appendingPathComponent(value + ".md").standardizedFileURL.path
      return unique(paths[Self.key(expected)] ?? [])?.url
    }
    let matches = names[Self.key(value)] ?? []
    let parent = source.deletingLastPathComponent().standardizedFileURL.path
    let nearest = matches.filter {
      $0.url.deletingLastPathComponent().standardizedFileURL.path == parent
    }
    return (unique(nearest) ?? unique(matches))?.url
  }

  // References generated for file names containing brackets or '#' use a relative Markdown URL.
  // Resolve against the vault catalog only, never follow an arbitrary URL from the document.
  func resolveGenerated(_ markup: String, from source: URL) -> URL? {
    if let link = WikiLink.references(in: markup).first { return resolve(link.target, from: source) }
    guard let opening = markup.range(of: "](<./", options: .backwards), markup.hasSuffix(">)"),
          let path = markup[opening.upperBound...].dropLast(2).removingPercentEncoding,
          path.lowercased().hasSuffix(".md") else { return nil }
    return resolve("./" + path, from: source)
  }

  private func unique(_ notes: [NoteFile]) -> NoteFile? { notes.count == 1 ? notes.first : nil }

  private static func key(_ value: String) -> String {
    value.precomposedStringWithCanonicalMapping.folding(
      options: [.caseInsensitive, .widthInsensitive], locale: nil)
  }
}

struct MarkdownBlock: Identifiable {
  let id: Int
  let source: String
  let length: Int
  let isCode: Bool
  let separator: String

  var range: NSRange { NSRange(location: id, length: length) }
  var anchor: String? {
    guard !isCode else { return nil }
    if let marker = source.firstMatch(of: /(?:^|\s)(\^[a-zA-Z0-9-]+)$/) {
      return String(marker.output.1)
    }
    return source.firstMatch(of: /^#{1,6}\s+(.+)$/).map { String($0.output.1) }
  }

  static func parse(_ document: String) -> [MarkdownBlock] {
    let body = NoteFiles.body(document)
    let text =
      body.hasPrefix("\u{feff}") && body.utf8.count == document.utf8.count
      ? String(body.dropFirst()) : body
    var offset = document.utf16.count - text.utf16.count
    var lines: [MarkdownBlock] = []
    var fence: (character: Character, count: Int)?
    for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(raw)
      let suffix = raw.endIndex < text.endIndex ? String(text[raw.endIndex]) : ""
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      let leading = trimmed.prefix { $0 == trimmed.first }
      let marker = leading.count >= 3 && (trimmed.first == "\u{60}" || trimmed.first == "~")
      let fenced = fence != nil || marker
      if let current = fence {
        if marker, leading.first == current.character, leading.count >= current.count,
          trimmed.dropFirst(leading.count).trimmingCharacters(in: .whitespaces).isEmpty
        {
          fence = nil
        }
      } else if marker, let first = leading.first {
        fence = (first, leading.count)
      }
      lines.append(
        MarkdownBlock(
          id: offset, source: line, length: raw.utf16.count, isCode: fenced, separator: suffix))
      offset += raw.utf16.count + suffix.utf16.count
    }
    return lines
  }

  /// Quick Class writes this scaffold into ordinary Markdown. Keep the lines
  /// for editing, dates, tasks, search and citation offsets. Exclude them only
  /// when identifying the student's words. No month names or locale assumptions.
  static func classScaffold(in blocks: [Self]) -> Set<Int> {
    guard let header = blocks.firstIndex(where: { !$0.isCode && $0.source == "## Key ideas" }),
          blocks.contains(where: { !$0.isCode && $0.source == "## Next actions" }) else { return [] }
    let builtIn: Set<String> = ["## Key ideas", "## Questions", "## Next actions",
      "- [ ] Review these notes", "- [x] Review these notes", "- [X] Review these notes"]
    var offsets = Set(blocks.lazy.filter { !$0.isCode && builtIn.contains($0.source) }.map(\.id))
    // Only a short timestamp directly under the title can be a template date.
    // Preserve later dated observations, measurements and user-entered prose.
    let intro = blocks[..<header].filter { !$0.source.trimmingCharacters(in: .whitespaces).isEmpty }
    if intro.count == 2, intro[0].source.hasPrefix("# "), !intro[1].isCode, intro[1].length <= 100 {
      let date = intro[1].source
      if date.firstMatch(of: /\p{N}{4}/) != nil,
         date.firstMatch(of: /(?:^|[^\p{N}])\p{N}{1,2}[:.：]\p{N}{2}(?:[^\p{N}]|$)/) != nil {
        offsets.insert(intro[1].id)
      }
    }
    return offsets
  }

  var ideaText: String? {
    guard !isCode, (16...4000).contains(length) else { return nil }
    let text = source.trimmingCharacters(in: .whitespaces)
    guard let first = text.first, !"#>|<!".contains(first), !text.contains("]("), !text.contains("[["),
          !text.contains("`"), !text.contains("://"), text.split(whereSeparator: \.isWhitespace).count >= 4 else { return nil }
    // The default Quick Class task and datestamp are the same on many pages.
    // They must never be the reason to add a permanent reference.
    guard text.firstMatch(of: /^(?:[-*+]|\d+[.)])\s+\[[ xX]\]\s/) == nil,
          text.firstMatch(of: /^\d{1,2}\s+\w+\s+\d{4}\s+at\s+/) == nil,
          text.firstMatch(of: /^\w+\s+\d{1,2},\s+\d{4}\s+at\s+/) == nil else { return nil }
    return String(text.prefix(560))
  }

  /// Keep source offsets for insertion and sample throughout longer documents.
  static func ideaBlocks(in blocks: [Self], limit: Int = 6) -> [Self] {
    guard limit > 0 else { return [] }
    let scaffold = classScaffold(in: blocks)
    let prose = blocks.filter { !scaffold.contains($0.id) && $0.ideaText != nil }
    if limit == 1 { return Array(prose.prefix(1)) }
    guard prose.count > limit else { return prose }
    return (0..<limit).map { prose[$0 * (prose.count - 1) / (limit - 1)] }
  }

  static let semanticMarker = "> Same idea · "
  static let referenceMarker = "> See also · "

  var generatedReference: String? {
    for prefix in [Self.semanticMarker, Self.referenceMarker] where !isCode && source.hasPrefix(prefix) {
      let ref = String(source.dropFirst(prefix.count))
      // A student can turn an automatic link into an ordinary quote by
      // adding their own words. Never hide or remove those words as a card.
      guard ref.wholeMatch(of: /\[\[[^\[\]#\r\n]+\]\]/) != nil ||
              ref.wholeMatch(of: /\[(?:\\.|[^\[\]\\])*\]\(<\.\/[a-zA-Z0-9_.~%\/-]+\.md>\)/) != nil
      else { continue }
      return ref
    }
    return nil
  }

  static func references(in blocks: [Self]) -> [WikiLink] {
    blocks.filter { !$0.isCode }.flatMap { block -> [WikiLink] in
      let links = WikiLink.references(in: block.source)
      if links.isEmpty, let ref = block.generatedReference, let open = ref.range(of: "](<./", options: .backwards),
         ref.hasSuffix(">)"), let path = ref[open.upperBound...].dropLast(2).removingPercentEncoding,
         path.lowercased().hasSuffix(".md") {
        return [WikiLink(relativePath: "./" + path)]
      }
      return links
    }
  }

  static func wikiLinks(in document: String) -> [WikiLink] {
    references(in: parse(document))
  }
}

enum BlockKind: String, CaseIterable, Identifiable {
  case text = "Paragraph"
  case heading = "Heading"
  case bullet = "Bullet list"
  case task = "To-do"
  case quote = "Quote"
  case divider = "Divider"
  case table = "Table"
  case code = "Code"
  case numbered = "Numbered"
  case whiteboard = "Whiteboard"
  case definition = "Definition", example = "Example", recall = "Recall toggle"
  case diagram = "Study diagram", illustration = "Illustration", browser = "Web research"

  var id: Self { self }

  var symbol: String {
    switch self {
    case .text: "text.alignleft"
    case .heading: "textformat.size"
    case .bullet: "list.bullet"
    case .task: "checklist"
    case .quote: "quote.opening"
    case .divider: "minus"
    case .table: "tablecells"
    case .code: "chevron.left.forwardslash.chevron.right"
    case .numbered: "list.number"
    case .whiteboard: "pencil.and.scribble"
    case .definition: "text.book.closed"
    case .example: "lightbulb"
    case .recall: "rectangle.expand.vertical"
    case .diagram: "point.3.connected.trianglepath.dotted"
    case .illustration: "photo.artframe"
    case .browser: "safari"
    }
  }

  var markdown: String {
    switch self {
    case .text: ""
    case .heading: "## "
    case .bullet: "- "
    case .task: "- [ ] "
    case .quote: "> "
    case .divider: "***"
    case .numbered: "1. "
    case .table: "| Column | Value |\n| --- | --- |\n| Item | Detail |"
    case .code: "\u{60}\u{60}\u{60}\n\n\u{60}\u{60}\u{60}"
    case .whiteboard: "/whiteboard"
    case .definition: "> **Definition** — "
    case .example: "> **Example** — "
    case .recall: "<details><summary>Question</summary>Answer</details>"
    case .diagram, .illustration, .browser: ""
    }
  }
}

/// The replacement covers the unfinished token at the caret, in the original Markdown line.
struct WikiCompletion {
  let query: String
  let range: Range<String.Index>

  static func at(_ caret: String.Index, in text: String) -> Self? {
    guard let position = caret.samePosition(in: text) else { return nil }
    let prefix = text[..<position]
    guard let opening = prefix.range(of: "[[", options: .backwards) else { return nil }
    let before = prefix[..<opening.lowerBound]
    guard before.reversed().prefix(while: { $0 == "\\" }).count.isMultiple(of: 2) else {
      return nil
    }
    // A Markdown code span closes with a backtick run of the same length.
    var fence: Int?
    for token in before.matches(of: /`+/) {
      let count = token.output.count
      if fence == count { fence = nil } else if fence == nil { fence = count }
    }
    let query = prefix[opening.upperBound...]
    guard fence == nil, !query.contains(where: { "[]|#".contains($0) || $0.isNewline }) else {
      return nil
    }
    let end = text[caret...].hasPrefix("]]") ? text.index(caret, offsetBy: 2) : caret
    return Self(query: String(query), range: opening.lowerBound..<end)
  }

  static func link(to page: NoteFile, from source: URL, in index: WikiLinkIndex) -> String {
    let stem = page.url.deletingPathExtension().lastPathComponent
    let path = page.url.pathComponents.dropFirst(index.vault.pathComponents.count).joined(
      separator: "/")
    let reference = index.resolve(stem, from: source) == page.url ? stem : String(path.dropLast(3))
    if reference.contains(where: { "#|[]".contains($0) || $0.isNewline })
      || index.resolve(reference, from: source) != page.url
    {
      let base = source.deletingLastPathComponent().pathComponents
      let target = page.url.pathComponents
      let common = zip(base, target).prefix { $0.0 == $0.1 }.count
      let components =
        Array(repeating: "..", count: base.count - common) + Array(target.dropFirst(common))
      let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
      let href = components.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }
        .joined(separator: "/")
      let label = page.title.reduce(into: "") { value, ch in
        if "\\[]".contains(ch) { value.append("\\") }
        value.append(ch)
      }
      return "[\(label)](<./\(href)>)"
    }
    let alias =
      page.title == reference || page.title.contains(where: { "|[]".contains($0) || $0.isNewline })
      ? "" : "|" + page.title
    return "[[\(reference)\(alias)]]"
  }
}
