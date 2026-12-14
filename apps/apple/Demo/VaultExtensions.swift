import Foundation
import SwiftUI

enum VaultTemplate {
  static func render(_ source: String, title: String, now: Date = Date(), timeZone: TimeZone = .current) -> String {
    let pattern = #"<%\s*tp\.file\.title\s*%>|<%\s*tp\.date\.now\(\s*(?:"([A-Za-z0-9 :/.,-]+)")?\s*\)\s*%>|\{\{(title|date|time)\}\}"#
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return source }
    let original = source as NSString
    let output = NSMutableString(string: source)
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    let supported = ["YYYY-MM-DD": "yyyy-MM-dd", "DD/MM/YYYY": "dd/MM/yyyy",
                     "MMMM D, YYYY": "MMMM d, yyyy", "dddd": "EEEE", "HH:mm": "HH:mm"]
    for match in expression.matches(in: source, range: NSRange(location: 0, length: original.length)).reversed() {
      let token = original.substring(with: match.range)
      if token.contains("title") { output.replaceCharacters(in: match.range, with: title); continue }
      let format = match.range(at: 1).location == NSNotFound
        ? (token == "{{time}}" ? "HH:mm" : "YYYY-MM-DD") : original.substring(with: match.range(at: 1))
      guard let dateFormat = supported[format] else { continue }
      formatter.dateFormat = dateFormat
      output.replaceCharacters(in: match.range, with: formatter.string(from: now))
    }
    return String(output)
  }
}

struct VaultQuery {
  enum Scope: Equatable { case vault, folder(String), tag(String) }
  struct Column: Equatable { let key: String; let label: String }
  let scope: Scope
  let columns: [Column]
  let limit: Int
  let table: Bool

  struct Invalid: LocalizedError {
    var errorDescription: String? { "Use LIST or TABLE with optional FROM \"Folder\" or FROM #tag and LIMIT 1–100." }
  }

  init(_ text: String) throws {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let match = query.wholeMatch(of: /(?is)(LIST|TABLE)(?:\s+(.*?))?(?:\s+FROM\s+(?:"([^"\r\n]*)"|#([\p{L}\p{N}_\/-]+)))?(?:\s+LIMIT\s+([0-9]+))?/) else { throw Invalid() }
    table = match.output.1.uppercased() == "TABLE"
    let projection = match.output.2.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    // The optional projection cannot consume DQL clauses. Match clauses first for LIST and empty TABLE.
    if let bare = query.wholeMatch(of: /(?is)(?:LIST|TABLE)(?:\s+FROM\s+(?:"([^"\r\n]*)"|#([\p{L}\p{N}_\/-]+)))?(?:\s+LIMIT\s+([0-9]+))?/) {
      columns = []
      scope = try Self.scope(folder: bare.output.1, tag: bare.output.2)
      limit = try Self.limit(bare.output.3)
    } else {
      guard table, !projection.isEmpty else { throw Invalid() }
      let parts = projection.split(separator: ",", omittingEmptySubsequences: false)
      guard parts.count <= 6 else { throw Invalid() }
      columns = try parts.map {
        let field = $0.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = field.wholeMatch(of: /(?i)([a-z_][\w.-]*)(?:\s+AS\s+"([^"]+)")?/),
              !["from", "limit", "where", "sort"].contains(m.output.1.lowercased()) else { throw Invalid() }
        return Column(key: String(m.output.1), label: String(m.output.2 ?? m.output.1))
      }
      scope = try Self.scope(folder: match.output.3, tag: match.output.4)
      limit = try Self.limit(match.output.5)
    }
  }

  private static func scope(folder: Substring?, tag: Substring?) throws -> Scope {
    if let folder, !folder.isEmpty {
      let parts = folder.split(separator: "/", omittingEmptySubsequences: false)
      guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { throw Invalid() }
      return .folder(String(folder))
    }
    return tag.map { Scope.tag($0.lowercased()) } ?? .vault
  }

  private static func limit(_ number: Substring?) throws -> Int {
    guard let number else { return 50 }
    guard let count = Int(number), (1...100).contains(count) else { throw Invalid() }
    return count
  }

  static func fences(in blocks: [MarkdownBlock]) -> [Int: String] {
    var result: [Int: String] = [:]
    var fence: (marker: Character, count: Int, id: Int?)?
    var lines: [String] = []
    for block in blocks where block.isCode {
      let line = block.source.trimmingCharacters(in: .whitespaces)
      if let f = fence {
        let run = line.prefix(while: { $0 == f.marker })
        if run.count >= f.count && line.dropFirst(run.count).trimmingCharacters(in: .whitespaces).isEmpty {
          if let id = f.id { result[id] = lines.joined(separator: "\n") }
          fence = nil; lines = []
        } else if f.id != nil { lines.append(block.source) }
      } else if block.isCode, let marker = line.first, marker == "`" || marker == "~" {
        let run = line.prefix(while: { $0 == marker })
        if run.count >= 3 {
          let info = line.dropFirst(run.count).trimmingCharacters(in: .whitespaces)
          fence = (marker, run.count, info.lowercased() == "dataview" ? block.id : nil)
        }
      }
    }
    return result
  }

  struct Row: Identifiable, Sendable {
    let url: URL
    let name: String
    let cells: [String]
    var id: URL { url }
  }
  struct Result: Sendable {
    var rows: [Row] = []
    var skipped = 0
  }

  func run(_ notes: [NoteFile], in vault: URL, draft: (url: URL, text: String)? = nil) throws -> Result {
    var result = Result()
    let root = NoteFiles.canonical(vault)
    let rootCount = root.pathComponents.count
    let needsMetadata = columns.contains { !$0.key.hasPrefix("file.") || $0.key == "file.tags" }
    let matchTag: String? = { if case let .tag(tag) = scope { return tag }; return nil }()
    for note in notes {
      try Task.checkCancellation()
      let path = note.url.pathComponents.dropFirst(rootCount).joined(separator: "/")
      if case let .folder(folder) = scope, !path.hasPrefix(folder + "/") { continue }
      var fields: [String: String] = [:], tags: Set<String> = []
      if matchTag != nil || needsMetadata {
        do {
          let source: String
          if let draft, draft.url.path == note.url.path { source = draft.text }
          else { source = try NoteFiles.read(note.url, in: root).0 }
          (fields, tags) = Self.metadata(source, inlineTags: matchTag != nil || columns.contains(where: { $0.key == "file.tags" }))
        } catch { result.skipped += 1; continue }
      }
      if let tag = matchTag, !tags.contains(where: { $0 == tag || $0.hasPrefix(tag + "/") }) { continue }
      let cells = columns.map { column -> String in
        switch column.key {
        case "file.name": return note.url.deletingPathExtension().lastPathComponent
        case "file.path": return path
        case "file.folder": return path.split(separator: "/").dropLast().joined(separator: "/")
        case "file.tags": return tags.sorted().map { "#" + $0 }.joined(separator: ", ")
        default: return fields[column.key] ?? "—"
        }
      }
      result.rows.append(Row(url: note.url, name: note.title, cells: cells))
      if result.rows.count >= limit { break }
    }
    return result
  }

  private static func metadata(_ source: String, inlineTags: Bool) -> ([String: String], Set<String>) {
    let body = NoteFiles.body(source)
    var fields: [String: String] = [:], tags: Set<String> = []
    if body.utf8.count < source.utf8.count {
      let header = source.prefix(source.count - body.count)
      var tagList = false
      func add(_ value: String) {
        let stripped = value.trimmingCharacters(in: CharacterSet(charactersIn: " []#'\""))
        if !stripped.isEmpty { tags.insert(stripped.lowercased()) }
      }
      for line in header.split(whereSeparator: \.isNewline).dropFirst() {
        if let m = line.firstMatch(of: /^([\w.-]+):(?:\s+(.*)|$)/) {
          let key = String(m.output.1)
          let value = m.output.2.map(String.init) ?? ""
          fields[key] = value.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
          tagList = key == "tags"
          if tagList { value.split(separator: ",").forEach { add(String($0)) } }
        } else if tagList, let m = line.firstMatch(of: /^\s*-\s+(.+)$/) {
          add(String(m.output.1))
        } else { tagList = false }
      }
    }
    if inlineTags {
      for block in MarkdownBlock.parse(source) where !block.isCode {
        for match in block.source.matches(of: /(?:^|\s)#([\p{L}\p{N}_\/-]+)/) {
          tags.insert(match.output.1.lowercased())
        }
      }
    }
    return (fields, tags)
  }
}

struct VaultExtensions: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @State private var choosing = false
  @State private var search = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Button("Insert vault template…", systemImage: "doc.on.doc") { search = ""; choosing = true }
      Button("Insert live query", systemImage: "tablecells") {
        let folder = note.deletingLastPathComponent().pathComponents.dropFirst(session.vault?.pathComponents.count ?? 0).joined(separator: "/")
        let from = folder.isEmpty || folder.contains("\"") || folder.contains(where: \.isNewline) ? "" : " FROM \"" + folder + "\""
        session.pageCommands.send(.markup("```dataview\nLIST" + from + " LIMIT 10\n```"))
      }
    }
    .disabled(session.isEditing)
    .sheet(isPresented: $choosing) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Insert a vault template").font(.headline)
        TextField("Find a Markdown page", text: $search)
        List {
          ForEach(session.catalog.notes.filter {
            $0.url != note && (search.isEmpty || session.relativePath($0).localizedCaseInsensitiveContains(search))
          }) { page in
            Button {
              guard let vault = session.vault, session.note == note else { return }
              do {
                let template = try NoteFiles.read(page.url, in: vault).0
                let expanded = VaultTemplate.render(NoteFiles.body(template), title: note.deletingPathExtension().lastPathComponent)
                choosing = false
                session.pageCommands.send(.markup(expanded))
              } catch { choosing = false; session.error = error.localizedDescription }
            } label: {
              VStack(alignment: .leading) { Text(page.title); Text(session.relativePath(page)).font(.caption).foregroundStyle(.secondary) }
            }.buttonStyle(.plain)
          }
        }
        HStack { Spacer(); Button("Cancel") { choosing = false }.keyboardShortcut(.cancelAction) }
      }.padding(18).frame(width: 410, height: 370)
    }
  }
}

struct VaultQueryResults: View {
  @ObservedObject var session: NotesSession
  let query: String
  @State private var output: VaultQuery.Result?
  @State private var error: String?
  private struct Revision: Equatable { let query: String; let vault: URL?; let text, catalog: UInt64 }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if let error { Label(error, systemImage: "exclamationmark.circle").font(.caption) }
      else if let output {
        if output.rows.isEmpty { Text("No matching notes").foregroundStyle(.secondary) }
        else {
          ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
              if let parsed = try? VaultQuery(query), parsed.table {
                GridRow {
                  Text("File")
                  ForEach(parsed.columns.indices, id: \.self) { Text(parsed.columns[$0].label) }
                }.font(.caption.weight(.semibold))
              }
              ForEach(output.rows) { row in
                GridRow {
                  Button(row.name) { session.openLinkedPage(row.url) }.buttonStyle(.link)
                  ForEach(row.cells.indices, id: \.self) { Text(verbatim: row.cells[$0]) }
                }
              }
            }
          }
        }
        if output.skipped > 0 { Text("\(output.skipped) unreadable notes skipped").font(.caption).foregroundStyle(.secondary) }
      } else { ProgressView().controlSize(.small) }
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    .task(id: Revision(query: query, vault: session.vault, text: session.textRevision, catalog: session.catalogRevision)) {
      guard let vault = session.vault else { return }
      do {
        try await Task.sleep(for: .milliseconds(250))
        let parsed = try VaultQuery(query)
        let notes = session.catalog.notes
        let draft = session.note.map { (url: $0, text: session.text) }
        let worker = Task.detached(priority: .utility) { try parsed.run(notes, in: vault, draft: draft) }
        let next = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        output = next; error = nil
      } catch is CancellationError { }
      catch { if !Task.isCancelled { self.error = error.localizedDescription; output = nil } }
    }
  }
}
