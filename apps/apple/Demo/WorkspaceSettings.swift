import SwiftUI

struct WorkspaceSettings: View {
  @ObservedObject var session: NotesSession
  @AppStorage("AetherNotes.personaliseWriting") private var personalised = true
  @AppStorage("AetherNotes.windowReflections") private var reflections = true
  @AppStorage("AetherNotes.workspaceTheme") private var theme = WorkspaceTheme.system
  @AppStorage("AetherNotes.showRecents") private var recents = true
  @AppStorage("AetherNotes.showTabs") private var tabs = true
  @AppStorage("AetherNotes.showExcerpts") private var excerpts = true
  @AppStorage("AetherNotes.writingSuggestions") private var suggestions = true

  var body: some View {
    TabView {
      general.tabItem { Label("Workspace", systemImage: "sidebar.left") }
      ChatGPTPreferences().tabItem { Label("ChatGPT", systemImage: "bubble.left.and.bubble.right") }
    }.frame(width: 460, height: 454)
      .tint(session.vaultStyle.effectiveAccent).preferredColorScheme(theme.scheme)
  }

  private var general: some View {
    Form {
      Section("Appearance") {
        Picker("Appearance", selection: $theme) {
          ForEach(WorkspaceTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
        Toggle("Glass reflections as the window moves", isOn: $reflections)
      }
      Section("Navigation") {
        Toggle("Recent notes in the sidebar", isOn: $recents)
        Toggle("Open note tabs above the page", isOn: $tabs)
        Toggle("Text previews in note lists and cards", isOn: $excerpts)
      }
      Section("Writing") {
        Toggle("Connect related notes automatically", isOn: $session.automaticLinks)
        Toggle("Suggestions while typing", isOn: $suggestions)
        Toggle("Use related notes and accepted phrasing", isOn: $personalised).disabled(!suggestions)
        Button("Forget learned phrases in this vault") { session.forgetPhrasing() }
          .disabled(session.vault == nil)
      }
    }.formStyle(.grouped)
  }
}
