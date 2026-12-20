import SwiftUI

struct WorkspaceSettings: View {
  @ObservedObject var session: NotesSession
  @AppStorage("AetherNotes.personaliseWriting") private var personalised = true
  @AppStorage("AetherNotes.reduceMotion") private var calm = false
  @AppStorage("AetherNotes.colourfulTools") private var colours: Bool?
  @Environment(\.accessibilityReduceMotion) private var systemCalm
  @AppStorage("AetherNotes.windowReflections") private var reflections = true
  @AppStorage("AetherNotes.simpleSurfaces") private var simpleSurfaces = false
  @AppStorage("AetherNotes.keepTopGlass") private var keepTopGlass = true
  @AppStorage("AetherNotes.adaptiveGlass") private var adaptiveGlass = true
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast
  @AppStorage("AetherNotes.workspaceTheme") private var theme = WorkspaceTheme.style
  @AppStorage("AetherNotes.homeWidgets") private var widgets = true
  @AppStorage("AetherNotes.showRecents") private var recents = true
  @AppStorage("AetherNotes.resumeTabs") private var resumeTabs = true
  @AppStorage("AetherNotes.showTabs") private var tabs = true
  @AppStorage("AetherNotes.showExcerpts") private var excerpts = true
  @AppStorage("AetherNotes.writingSuggestions") private var suggestions = true

  @AppStorage("AetherNotes.rememberQuiz") private var rememberQuiz = true
  @State private var quizCleared = false
  @AppStorage("AetherNotes.spelling") private var spelling = true
  @AppStorage("AetherNotes.autocorrect") private var autocorrect = true
  @AppStorage("AetherNotes.autoFinishDictation") private var autoFinish = true

  var body: some View {
    TabView {
      general.tabItem { Label("Workspace", systemImage: "sidebar.left") }
      writing.tabItem { Label("Writing & voice", systemImage: "text.cursor") }
      intelligence.tabItem { Label("On this Mac", systemImage: "cpu") }
      ChatGPTPreferences().tabItem { Label("ChatGPT", systemImage: "bubble.left.and.bubble.right") }
    }.frame(width: 520, height: 490)
      .tint(session.vaultStyle.effectiveAccent).preferredColorScheme(theme.scheme(for: session.vaultStyle.theme))
  }

  private var general: some View {
    Form {
      Section("Appearance") {
        Picker("Appearance", selection: $theme) {
          ForEach(WorkspaceTheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
        Picker("Sidebar icons", selection: $colours) {
          Text("Follow style").tag(nil as Bool?)
          Text("Colour").tag(true as Bool?)
          Text("Mono").tag(false as Bool?)
        }.pickerStyle(.segmented)
        Toggle("Reduce motion in Aether", isOn: $calm)
        if systemCalm {
          Text("Reduce Motion is on in macOS.").font(.caption).foregroundStyle(.secondary)
        }
        Toggle("Use lighter effects", isOn: $simpleSurfaces)
          .help("Reduce blur on the large panels and keep the writing tools in glass.")
        if simpleSurfaces {
          Toggle("Keep glass on top bars", isOn: $keepTopGlass)
            .help("Keep the top of the window translucent while using solid sidebars.")
            .disabled(reduceTransparency || contrast == .increased)
        } else {
          Toggle("Limit glass in Low Power Mode", isOn: $adaptiveGlass)
            .help("Keep glass at the top when your Mac is in Low Power Mode or gets very hot. Full glass returns automatically.")
            .disabled(reduceTransparency || contrast == .increased)
        }
        Toggle("Glass reflections as the window moves", isOn: $reflections)
          .disabled(systemCalm || calm || (simpleSurfaces && !keepTopGlass) || reduceTransparency || contrast == .increased)
        if reduceTransparency || contrast == .increased {
          Text("Glass is off while Reduce Transparency or Increase Contrast is on in macOS.").font(.caption)
        }
      }
      Section("Navigation") {
        Toggle("Quick Class and task widgets", isOn: $widgets)
        Toggle("Recent notes in the sidebar", isOn: $recents)
        Toggle("Open note tabs above the page", isOn: $tabs)
        Toggle("Return to my place when switching tabs", isOn: $resumeTabs)
        Toggle("Text previews in note lists and cards", isOn: $excerpts)
      }
    }.formStyle(.grouped)
  }

  private var writing: some View {
    Form {
      Section("Spelling") {
        Toggle("Underline misspelled words", isOn: $spelling)
        Toggle("Correct spelling as I type", isOn: $autocorrect).disabled(!spelling)
        Text("Uses your Mac’s spelling dictionary. Press ⌘Z to undo a correction.").font(.caption).foregroundStyle(.secondary)
      }
      Section("Completions") {
        Toggle("Suggestions while typing", isOn: $suggestions)
        Toggle("Use related notes and accepted phrasing", isOn: $personalised).disabled(!suggestions)
        Button("Forget learned phrases in this vault") { session.forgetPhrasing() }
          .disabled(session.vault == nil)
        Text("Tab accepts the preview. Esc dismisses it. Try /today, 10 plus 5 or the beginning of a sentence.")
          .font(.caption).foregroundStyle(.secondary)
        if let issue = session.writingIssue { Text(issue).font(.caption).foregroundStyle(.orange) }
      }
      Section("Dictation") {
        Toggle("Finish after a short pause", isOn: $autoFinish)
        Text("Press ⇧⌘D to dictate up to two minutes of English. Press it again to finish. For longer recordings use Class session (⇧⌘L).")
          .font(.caption).foregroundStyle(.secondary)
      }
    }.formStyle(.grouped)
  }

  @AppStorage("AetherNotes.automaticRecap") private var automaticRecap = true

  private var intelligence: some View {
    Form {
      Section("Connections") {
        Toggle("Find similar ideas even when wording changes", isOn: $session.semanticSuggestions)
        Toggle("Automatically link related notes after writing and after class", isOn: $session.automaticLinks)
        Text("Aether can add up to three links based on your text, class recording or script. Open Mind map (⌥⌘M) to see why. Remove a generated link to hide that match.")
          .font(.caption).foregroundStyle(.secondary)
        Text("Unfinished checks can resume for 24 hours when you reopen an unchanged note’s vault. Turn off automatic linking to clear them.")
          .font(.caption).foregroundStyle(.secondary)
        if let note = session.note, !session.dismissedLinks(for: note).isEmpty {
          Button("Restore hidden suggestions for this page") { session.resetConnections(for: note) }
        }
      }
      Section("Note recap") {
        Toggle("Pick key passages automatically after writing", isOn: $automaticRecap)
        Text("Aether looks for ideas, next steps and questions on this Mac. Click a passage at the bottom of the note to find its source. You can also run Note Recap from ⌘K.")
          .font(.caption).foregroundStyle(.secondary)
      }
      Section("Quick review") {
        Toggle("Remember quiz progress on this Mac", isOn: $rememberQuiz)
        Text("Aether prioritises questions you missed. It stores a hashed ID and review timing for up to 512 questions per vault. Your typed answers aren’t saved.")
          .font(.caption).foregroundStyle(.secondary)
        if let vault = session.vault {
          Button(quizCleared ? "Quiz history cleared" : "Clear quiz history for this vault") {
            ReviewProgress.forget(vault)
            quizCleared = true
          }.disabled(quizCleared)
        }
      }
      Section("Offline models") {
        LabeledContent("Writing and class briefs", value: "Qwen3 · 0.6B · Q4")
        LabeledContent("Dictation and recording", value: "Whisper · base.en")
        LabeledContent("Topic matching", value: "MiniLM · L6 v2")
        LabeledContent("App and model memory target", value: "3 GB combined")
        Text("These tools run on this Mac. Class audio is saved in the note’s assets folder, which may sync if you chose a cloud folder. Short dictation audio is temporary.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }.formStyle(.grouped)
  }
}
