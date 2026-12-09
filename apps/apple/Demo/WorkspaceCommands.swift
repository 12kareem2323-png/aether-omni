import SwiftUI

enum FinderTab: String, CaseIterable { case pages = "Notes", commands = "Commands" }

enum WorkspaceCommand: Hashable {
  case newNote, allNotes, star, focus, source, pageTools, settings, tool(VaultTool)

  @MainActor static func available(in session: NotesSession) -> [Self] {
    var items: [Self] = [.newNote, .allNotes]
    if session.note != nil {
      items += [.star, .focus, .source]
      if !session.isEditing && !session.writingFocus { items.append(.pageTools) }
    }
    items += VaultTool.allCases.filter { tool in
      session.note != nil || (tool != .claudian && tool != .tables)
    }.map(Self.tool)
    return items + [.settings]
  }

  @MainActor func label(in session: NotesSession) -> String {
    switch self {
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

  var searchTerms: String {
    switch self {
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
