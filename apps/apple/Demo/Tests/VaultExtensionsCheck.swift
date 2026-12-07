import Foundation

@main enum VaultExtensionsCheck {
  static func main() throws {
    let vault = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    let folder = vault.appendingPathComponent("Spring Term")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: vault) }
    let file = folder.appendingPathComponent("Résumé.md")
    let source = "---\nstatus: Ready\ntags:\n  - study/physics\n---\n# Mechanics\n\n#revision\n\n```swift\n#fake\n```"
    try source.write(to: file, atomically: true, encoding: .utf8)
    let catalog = try NoteFiles.catalog(vault)
    let template = "{{title}} <% tp.file.title %> {{date}} <% tp.date.now(\"DD/MM/YYYY\") %> <%* execute() %>"
    let filled = VaultTemplate.render(template, title: "Résumé", now: Date(timeIntervalSince1970: 86400),
                                      timeZone: TimeZone(secondsFromGMT: 0)!)
    precondition(filled == "Résumé Résumé 1970-01-02 02/01/1970 <%* execute() %>", filled)
    let limited = try VaultQuery("TABLE status AS \"Review\", file.path\nFROM \"Spring Term\"\nLIMIT 1")
    precondition(limited.scope == .folder("Spring Term") && limited.limit == 1)
    let projected = try limited.run(catalog.notes, in: vault)
    precondition(projected.rows.first?.cells == ["Ready", "Spring Term/Résumé.md"], "rows=\(projected.rows) notes=\(catalog.notes.map(\.url)) skipped=\(projected.skipped) scope=\(limited.scope) root=\(vault)")
    for dql in ["LIST FROM #study", "LIST FROM #revision", "LIST", "LIST LIMIT 2"] {
      let rows = try VaultQuery(dql).run(catalog.notes, in: vault).rows
      precondition(rows.map(\.url.path) == [file.path], dql)
    }
    let fenced = try VaultQuery("LIST FROM #fake").run(catalog.notes, in: vault)
    precondition(fenced.rows.isEmpty)
    let fromDraft = try VaultQuery("LIST FROM #new").run(catalog.notes, in: vault, draft: (file, "# New\n#new"))
    precondition(fromDraft.rows.count == 1)
    for bad in ["LIST FROM \"../Else\"", "LIST FROM #a WHERE x", "LIST LIMIT 500", "TABLE 1 + 2", "LIST FROM #revision OR #other"] {
      precondition((try? VaultQuery(bad)) == nil, bad)
    }
    let blocks = MarkdownBlock.parse("````swift\n```dataview\nLIST\n```\n````\n~~~dataview\nLIST LIMIT 10\n~~~")
    precondition(Array(VaultQuery.fences(in: blocks).values) == ["LIST LIMIT 10"])
    print("Vault template expansion, live page/folder/tag query, projection, cap, drafts, and fenced Markdown checks passed.")
  }
}
