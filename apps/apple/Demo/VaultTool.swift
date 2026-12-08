enum VaultTool: String, Identifiable, CaseIterable {
  case copilot, history, tables, calendar
  var id: Self { self }

  var label: String {
    switch self {
    case .copilot: "Ask Vault Copilot…"
    case .history: "Git History…"
    case .tables: "Edit Markdown Tables…"
    case .calendar: "Daily Notes Calendar…"
    }
  }

  var symbol: String {
    switch self {
    case .copilot: "text.bubble"
    case .history: "clock.arrow.circlepath"
    case .tables: "tablecells"
    case .calendar: "calendar"
    }
  }
}
