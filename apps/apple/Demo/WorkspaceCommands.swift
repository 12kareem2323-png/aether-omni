import SwiftUI

enum FinderTab: String, CaseIterable { case pages = "Notes", commands = "Commands" }

enum WorkspaceCommand: Hashable {
  case web(ResearchEngine, String)
  case findHere, cover, emblem, storage, chatStudy, exportPage, recap, quickClass, recording, search, recentlyDeleted, mindMap
  case tutor(String), find(String), connect, tasks, themed, applyTheme(NoteTheme)
  case goHome, makeHome, quickAdd, walkthrough, importFiles
  case newNote, allNotes, star, focus, source, pageTools, settings, tool(VaultTool)

  @MainActor static func available(in session: NotesSession) -> [Self] {
    var items: [Self] = [.tutor(""), .newNote, .quickClass, .search, .web(.google, ""), .tasks, .themed]
    if session.homeNote != nil { items.append(.goHome) }
    if !session.catalog.notes.isEmpty { items.append(.quickAdd) }
    if session.note != nil {
      items.append(.makeHome)
      items += [.recording, .mindMap, .connect, .star, .focus, .source, .emblem, .cover, .exportPage]
      if !session.isEditing { items += [.findHere, .recap] }
      if !session.isEditing && !session.writingFocus { items.append(.pageTools) }
    }
    items += [.allNotes, .chatStudy, .storage, .recentlyDeleted, .walkthrough]
    if session.vault != nil && !session.isImporting { items.append(.importFiles) }
    items += VaultTool.allCases.filter { tool in
      tool != .styleSettings && (session.note != nil || (tool != .claudian && tool != .tables))
    }.map(Self.tool)
    return items + [.settings]
  }

  @MainActor func label(in session: NotesSession) -> String {
    switch self {
    case .findHere: "Find in This Note"
    case .cover: "Change Page Cover"
    case .emblem: "Change Note Icon"
    case .chatStudy: "Ask ChatGPT"
    case .storage: "Linked Folders"
    case .web(let provider, let term): term.isEmpty ? "Research in Aether" : provider.rawValue + " • “" + term + "”"
    case .tutor(let question): question.isEmpty ? "Study Tutor" : "Ask “" + question + "”"
    case .find(let term): "Search for “" + term + "”"
    case .recap: "Note Recap"
    case .connect: "Link Related Notes"
    case .tasks: "Show Tasks"
    case .themed: "Change Theme"
    case .applyTheme(let theme): "Apply " + theme.rawValue
    case .goHome: "Open Home Note"
    case .makeHome: session.homeNote == session.note ? "Start in All Notes" : "Make Home Note"
    case .quickAdd: "Quick Add to Note"
    case .walkthrough: "Aether in 60 Seconds"
    case .importFiles: "Import Notes and Files…"
    case .quickClass: "Quick Class"
    case .recording: "Class Session"
    case .exportPage: "Export Web Page…"
    case .search: "Search Notes and Classes"
    case .recentlyDeleted: "Recently Deleted"
    case .mindMap: "Mind Map"
    case .newNote: "New Note"
    case .allNotes: "Show All Notes"
    case .star: session.note.map { session.pins.contains($0.path) } == true ? "Unstar Note" : "Star Note"
    case .focus: session.writingFocus ? "Exit Writing Focus" : "Enter Writing Focus"
    case .source: session.isEditing ? "Show Formatted Note" : "Show Markdown Source"
    case .pageTools: session.inspectorOpen ? "Hide Page Tools" : "Show Page Tools"
    case .settings: "Workspace Settings"
    case .tool(let tool): tool.label.replacingOccurrences(of: "…", with: "")
    }
  }

  var symbol: String {
    switch self {
    case .findHere: "magnifyingglass"
    case .cover: "photo.on.rectangle"
    case .emblem: "face.smiling"
    case .chatStudy: "bubble.left.and.text.bubble.right.fill"
    case .storage: "externaldrive.badge.icloud"
    case .web(let provider, _): provider.symbol
    case .tutor: "sparkles"
    case .find: "magnifyingglass"
    case .recap: "text.badge.star"
    case .connect: "link.badge.plus"
    case .tasks: "checklist"
    case .themed: "paintpalette"
    case .applyTheme(let theme): StudioLook(preset: theme).badge
    case .goHome, .makeHome: "house"
    case .quickAdd: "text.badge.plus"
    case .walkthrough: "play.rectangle"
    case .importFiles: "square.and.arrow.down"
    case .quickClass: "graduationcap"
    case .recording: "waveform"
    case .exportPage: "square.and.arrow.up"
    case .search: "text.magnifyingglass"
    case .recentlyDeleted: "trash"
    case .mindMap: "point.3.connected.trianglepath.dotted"
    case .newNote: "square.and.pencil"
    case .allNotes: "books.vertical"
    case .star: "star"
    case .focus: "arrow.up.left.and.arrow.down.right"
    case .source: "text.alignleft"
    case .pageTools: "sidebar.right"
    case .settings: "gearshape"
    case .tool(let tool): tool.symbol
    }
  }

  var shortcut: String? {
    switch self {
    case .web: "⌥⌘B"
    case .tutor: "⇧⌘J"
    case .findHere: "⌘F"
    case .search, .find: "⇧⌘F"
    case .mindMap: "⌥⌘M"
    case .quickAdd: "⌥⌘A"
    case .importFiles: "⇧⌘I"
    case .quickClass: "⇧⌘N"
    case .newNote: "⌘N"
    case .recording: "⇧⌘L"
    case .settings: "⌘,"
    case .source: "⌘E"
    case .pageTools: "⌥⌘I"
    case .focus: "⌥⌘↩"
    default: nil
    }
  }

  @MainActor static func ranked(_ input: String, in session: NotesSession) -> [Self] {
    let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let all = available(in: session)
    guard !query.isEmpty else { return all }
    let lower = query.localizedLowercase
    let ask = lower.hasPrefix("ask ") || lower.hasPrefix("tutor ")
    let question = ask ? String(query.drop(while: { !$0.isWhitespace }).drop(while: \.isWhitespace)) : query
    let find = lower.hasPrefix("find ") || lower.hasPrefix("search ")
    let prefix = lower.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
    if ["brain", "graph", "graph view", "brain map", "vault map", "knowledge graph"].contains(lower) { return [.tool(.atlas)] }
    if ["chatgpt", "chat gpt", "ask chatgpt", "ask chat gpt"].contains(lower) { return [.chatStudy] }
    if ["google drive", "icloud drive", "one drive", "onedrive", "dropbox"].contains(lower) { return [.storage] }
    if ["google", "scholar", "web"].contains(prefix) {
      let term = String(query.drop(while: { !$0.isWhitespace }).drop(while: \.isWhitespace))
      let engine: ResearchEngine = prefix == "scholar" ? .scholar : .google
      return [.web(engine, term)] + (term.isEmpty ? [] : [.find(term), .tutor(term)])
    }
    let educational = ask || query.hasSuffix("?") || ["explain","why","what","how","when","which","teach","quiz","where"].contains(prefix)
    let terms = lower.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    let matches = all.enumerated().compactMap { offset, command -> (Self, Int)? in
      let label = command.label(in: session).localizedLowercase
      let tokens = label + " " + command.searchTerms
      guard !terms.isEmpty, terms.allSatisfy({ tokens.contains($0) }) else { return nil }
      let score = label == lower ? 4 : label.hasPrefix(lower) ? 3 : label.contains(lower) ? 2 : 1
      return (command, score * 100 - offset)
    }.sorted { $0.1 > $1.1 }.map(\.0)
    if find {
      let term = String(query.drop(while: { !$0.isWhitespace }).drop(while: \.isWhitespace))
      return [.find(term)] + matches
    }
    if educational || TutorRoute.explicit(query) != nil {
      return [.tutor(question)] + matches.filter { $0 != .tutor("") } + [.find(question), .web(.google, question)]
    }
    if query.count < 2 { return matches }
    let explicitTheme = ["theme", "themes", "apply", "style"].contains(prefix)
    let name = explicitTheme ? terms.dropFirst().filter { $0 != "theme" }.joined(separator: " ") : lower
    let themes = NoteTheme.allCases.filter { theme in
      (name.isEmpty && explicitTheme) || (!name.isEmpty && (explicitTheme ? theme.searchText : theme.rawValue).lowercased().contains(name))
    }.map(Self.applyTheme)
    if explicitTheme && !name.isEmpty && !themes.isEmpty { return themes + matches + [.find(query)] }
    return matches + themes + [.find(query), .tutor(question), .web(.google, query)]
  }

  var searchTerms: String {
    switch self {
    case .findHere: "find this page match words next previous search paragraph"
    case .cover: "add cover landscape illustration banner artwork page picture"
    case .emblem: "emoji custom icons symbol page badge emblem personalise"
    case .chatStudy: "chat gpt codex openai connect account study guide quiz compare selected notes online"
    case .storage: "google drive onedrive one drive icloud dropbox cloud storage sync open copy vault"
    case .web: "research web browser google webkit wikipedia scholar internet sources"
    case .tutor: "assistant ask ai explain help study learn lesson quiz physics homework question"
    case .find: ""
    case .recap: "summarise summarize summary study recap ai next steps questions actions deadline"
    case .connect: "link automatically by meaning ai find connections same topic related concepts"
    case .tasks: "checklist to do items unfinished"
    case .themed: "themes appearance glass styles colour dark light typeface"
    case .applyTheme(let theme): theme.rawValue
    case .quickAdd: "quickadd capture template task append log"
    case .walkthrough: "tutorial video tour practise practice lesson balanced forces start getting started help learn whiteboard"
    case .importFiles: "browser demo save for mac transfer bring zip folder craft markdown pdf picture files"
    case .goHome: "homepage start page"
    case .makeHome: "homepage startup choose first launch page"
    case .quickClass: "create lecture study template"
    case .recording: "microphone audio record transcript class import brief"
    case .exportPage: "save html publish share blog web preview webpage handout"
    case .search: "full text find words paragraph recordings speech scripts"
    case .recentlyDeleted: "undo restore recover trash bin"
    case .mindMap: "connections link related notes ideas topic"
    case .newNote: "create page document"
    case .allNotes: "library folder home"
    case .star: "favourite favorite bookmark pin"
    case .focus: "hide distractions"
    case .source: "raw editor preview"
    case .pageTools: "inspector sidebar insert format"
    case .settings: "appearance theme layout preferences previews suggestions tabs"
    case .tool(.calendar): "today journal diary"
    case .tool(.styleSettings): "theme font colour color"
    case .tool(.kanban): "board columns"
    default: ""
    }
  }
}
