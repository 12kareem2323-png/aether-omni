import Foundation

struct PreviewPage: Sendable {
  let note: NoteFile
  let blocks: [MarkdownBlock]
  let shortened: Bool
  let related: [RelatedPage]

  func next(excluding history: [NoteFile]) -> NoteFile? {
    let visited = Set(history.map(\.id))
    return related.first { !visited.contains($0.id) }?.page
  }

  static func load(note: NoteFile, draft: String?, vault: URL, notes: [NoteFile], ideas: [IdeaMatch] = [], dismissed: Set<URL> = []) throws -> Self {
    let source = try draft ?? NoteFiles.read(note.url, in: vault).0
    let body = NoteFiles.body(source)
    try Task.checkCancellation()
    let excerpt = body.prefix(12_000)
    var blocks = MarkdownBlock.parse(String(excerpt))
    if let first = blocks.firstIndex(where: { !$0.source.trimmingCharacters(in: .whitespaces).isEmpty }),
       blocks[first].source == "# " + note.title { blocks.remove(at: first) }
    let related = KnowledgeConnections.matches(for: note.url, title: note.title, body: body, in: vault, notes: notes, ideas: ideas, dismissed: dismissed)
    try Task.checkCancellation()
    return Self(note: note, blocks: blocks.filter { !$0.source.isEmpty }, shortened: excerpt.endIndex != body.endIndex, related: related)
  }
}
