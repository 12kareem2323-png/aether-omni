enum VaultTool: String, Identifiable, CaseIterable {
  case copilot, history, tables, calendar, taskNotes, claudian, styleSettings, kanban, atlas
  var id: Self { self }

  var label: String {
    switch self {
    case .atlas: "Vault Map…"
    case .copilot: "Ask Vault Copilot…"
    case .history: "Git History…"
    case .tables: "Edit Markdown Tables…"
    case .calendar: "Daily Notes Calendar…"
    case .taskNotes: "TaskNotes…"
    case .claudian: "Claudian · Ask This Note…"
    case .styleSettings: "Style Settings…"
    case .kanban: "Kanban Board…"
    }
  }

  var symbol: String {
    switch self {
    case .atlas: "point.3.connected.trianglepath.dotted"
    case .copilot: "text.bubble"
    case .history: "clock.arrow.circlepath"
    case .tables: "tablecells"
    case .calendar: "calendar"
    case .taskNotes: "timer"
    case .claudian: "text.bubble"
    case .styleSettings: "paintpalette"
    case .kanban: "rectangle.split.3x1"
    }
  }
}
