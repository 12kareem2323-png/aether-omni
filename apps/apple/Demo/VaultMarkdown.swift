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
  static func references(in line: String) -> [WikiLink] {
    guard line.contains("[[") else { return [] }
    return line.matches(of: NotePatterns.current.wiki).compactMap { match in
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
    guard line.contains("[[") else { return line }
    var result = line
    for match in line.matches(of: NotePatterns.current.wiki).reversed() {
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
  private let rootAliases: [String]
  private var paths = [String: [URL]]()
  private var names = [String: [URL]]()

  init(vault: URL, notes: [NoteFile]) {
    let root = NoteFiles.canonical(vault)
    self.vault = root
    // A file's standardised *file* URL can change spelling after it moves
    // to the Bin (/private/var vs /var). Resolve the vault's aliases once.
    // All note keys below use lexical path normalisation, even after deletion.
    rootAliases = Set([vault.standardized.path, root.standardizedFileURL.path])
      .filter { $0 != root.path }.map { $0 + "/" }
    paths.reserveCapacity(notes.count)
    names.reserveCapacity(notes.count)
    for note in notes { insert(note.url) }
  }

  private func pathKey(_ url: URL) -> String {
    let path = url.standardized.path
    for alias in rootAliases where path.hasPrefix(alias) {
      return Self.key(vault.path + "/" + path.dropFirst(alias.count))
    }
    return Self.key(path)
  }

  // A canonical URL appears once in a catalogue. Keep every distinct URL
  // in a folded bucket so ambiguous names never choose an arbitrary target.
  mutating func insert(_ url: URL) {
    paths[pathKey(url), default: []].append(url)
    names[Self.key(url.deletingPathExtension().lastPathComponent), default: []].append(url)
  }

  mutating func remove(_ url: URL) {
    let path = pathKey(url)
    let name = Self.key(url.deletingPathExtension().lastPathComponent)
    paths[path]?.removeAll { $0 == url }
    names[name]?.removeAll { $0 == url }
    if paths[path]?.isEmpty == true { paths[path] = nil }
    if names[name]?.isEmpty == true { names[name] = nil }
  }

  func resolve(_ reference: String, from source: URL) -> URL? {
    if reference.isEmpty { return source }
    let path =
      (reference as NSString).pathExtension.lowercased() == "md"
      ? String(reference.dropLast(3)) : reference
    let relative = path.hasPrefix("./") || path.hasPrefix("../")
    let value = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    if relative || value.contains("/") || path.hasPrefix("/") {
      let base = relative ? source.deletingLastPathComponent() : vault
      let expected = base.appendingPathComponent(value + ".md", isDirectory: false)
      return unique(paths[pathKey(expected)] ?? [])
    }
    let matches = names[Self.key(value)] ?? []
    if matches.count <= 1 { return matches.first }
    let parent = source.deletingLastPathComponent().standardized.path
    let nearest = matches.filter {
      $0.deletingLastPathComponent().standardized.path == parent
    }
    return unique(nearest)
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

  private func unique(_ notes: [URL]) -> URL? { notes.count == 1 ? notes.first : nil }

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
    if let marker = source.firstMatch(of: NotePatterns.current.anchor) {
      return String(marker.output.1)
    }
    return source.firstMatch(of: NotePatterns.current.heading).map { String($0.output.1) }
  }

  static func parse(_ document: String) -> [MarkdownBlock] {
    let body = NoteFiles.body(document)
    let text =
      body.hasPrefix("\u{feff}") && body.utf8.count == document.utf8.count
      ? String(body.dropFirst()) : body
    var offset = document.utf16.count - text.utf16.count
    var lines: [MarkdownBlock] = []
    var fence: (character: Character, count: Int)?
    // Read UTF-8 line boundaries once. All outputs still use TextKit's
    // UTF-16 ranges. Keep original separators, including a final empty row.
    var storage = text
    storage.withUTF8 { bytes in
      var start = 0
      while true {
        var end = start
        var width = 0
        // UTF-8 continuation bytes cannot start a newline. Recognise LF,
        // VT, FF, CR, CRLF, U+0085 (NEL), U+2028 and U+2029 as Swift does.
        findBreak: while end < bytes.count {
          switch bytes[end] {
          case 10...13:
            width = bytes[end] == 13 && end + 1 < bytes.count && bytes[end + 1] == 10 ? 2 : 1
            break findBreak
          case 0xc2 where end + 1 < bytes.count && bytes[end + 1] == 0x85:
            width = 2
            break findBreak
          case 0xe2 where end + 2 < bytes.count && bytes[end + 1] == 0x80
            && (bytes[end + 2] == 0xa8 || bytes[end + 2] == 0xa9):
            width = 3
            break findBreak
          default: end += 1
          }
        }
        let line = String(decoding: bytes[start..<end], as: UTF8.self)
        let suffix = String(decoding: bytes[end..<(end + width)], as: UTF8.self)
        // A fence can only begin at an indented or unindented marker.
        // Check the first byte before invoking the Unicode whitespace rules.
        var fenced = fence != nil
        if let byte = line.utf8.first, byte == 96 || byte == 126 || byte <= 32 || byte >= 128 {
          let trimmed = line.trimmingCharacters(in: .whitespaces)
          if let first = trimmed.first, first == "\u{60}" || first == "~" {
            let count = trimmed.prefix { $0 == first }.count
            if count >= 3 {
              fenced = true
              if let current = fence {
                if first == current.character, count >= current.count,
                  trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty {
                  fence = nil
                }
              } else { fence = (first, count) }
            }
          }
        }
        let length = line.utf16.count
        lines.append(MarkdownBlock(id: offset, source: line, length: length, isCode: fenced, separator: suffix))
        if width == 0 { break }
        offset += length + suffix.utf16.count
        start = end + width
      }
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
      if date.firstMatch(of: NotePatterns.current.year) != nil,
         date.firstMatch(of: NotePatterns.current.timestamp) != nil {
        offsets.insert(intro[1].id)
      }
    }
    return offsets
  }

  private var ideaCandidate: String? {
    guard !isCode, (16...4000).contains(length) else { return nil }
    let text = source.trimmingCharacters(in: .whitespaces)
    guard let first = text.first, !"#>|<!".contains(first) else { return nil }
    let bytes = text.utf8
    guard !bytes.contains(96), !(bytes.contains(93) && text.contains("](")),
          !(bytes.contains(91) && text.contains("[[")),
          !(bytes.contains(58) && text.contains("://")) else { return nil }

    // Stop after four words. Splitting the full paragraph into substrings is
    // costly when picking just six passages from a long lecture.
    var words = 0, inWord = false
    for letter in text {
      if letter.isWhitespace { inWord = false }
      else if !inWord {
        words += 1
        if words == 4 { break }
        inWord = true
      }
    }
    guard words >= 4 else { return nil }

    // Dates and default tasks in the Quick Class scaffold are not evidence
    // that two lessons are about the same thing. Only run a regex when its
    // required punctuation or leading digit could actually be present.
    if bytes.contains(91), text.firstMatch(of: NotePatterns.current.taskPrefix) != nil { return nil }
    if (!first.isASCII || first.isNumber), text.firstMatch(of: NotePatterns.current.dayFirst) != nil { return nil }
    if bytes.contains(44), text.firstMatch(of: NotePatterns.current.monthFirst) != nil { return nil }
    return text
  }

  var ideaText: String? { ideaCandidate.map { String($0.prefix(560)) } }

  /// Keep source offsets for insertion and sample throughout longer documents.
  static func ideaBlocks(in blocks: [Self], limit: Int = 6) -> [Self] {
    guard limit > 0 else { return [] }
    let scaffold = classScaffold(in: blocks)
    // Keep indexes only. Retaining a second array of every paragraph makes
    // large note saves compete with the editor for memory.
    var positions = [Int]()
    for index in blocks.indices {
      if !scaffold.contains(blocks[index].id), blocks[index].ideaCandidate != nil {
        if limit == 1 { return [blocks[index]] }
        positions.append(index)
      }
    }
    guard positions.count > limit else { return positions.map { blocks[$0] } }
    return (0..<limit).map { blocks[positions[$0 * (positions.count - 1) / (limit - 1)]] }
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
    for token in before.matches(of: NotePatterns.current.backticks) {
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

  static func link(to page: NoteFile, from source: URL, in index: WikiLinkIndex, label selected: String? = nil) -> String {
    let title = selected ?? page.title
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
      let label = title.reduce(into: "") { value, ch in
        if "\\[]".contains(ch) { value.append("\\") }
        value.append(ch)
      }
      return "[\(label)](<./\(href)>)"
    }
    let alias =
      title.utf8.elementsEqual(reference.utf8) || title.contains(where: { "|[]".contains($0) || $0.isNewline })
      ? "" : "|" + title
    return "[[\(reference)\(alias)]]"
  }
}
