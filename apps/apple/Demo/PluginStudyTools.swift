import AppKit
import SwiftUI

struct PluginStudyTools: View {
  let markdown: String
  let note: URL?
  var insertMarkdown: ((String) -> Void)? = nil
  var jumpToHeading: ((String) -> Void)? = nil
  var replaceBody: ((String, String) -> Bool)? = nil
  @State private var rewrite: Rewrite?
  private struct Rewrite: Identifiable {
    let id = UUID()
    let action: PluginWritingAction
    let original: String
    let updated: String
  }
  @State private var tableOutput: String?
  @State private var conversionError: String?
  @State private var analysis: PluginNoteInsights?
  @State private var reviewing = false
  @State private var browsing = false
  private struct Source: Equatable { let note: URL?; let text: String }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text("Study tools").font(.headline)
      if let analysis {
        LabeledContent("Reading time", value: "\(analysis.readingMinutes) min")
          .help("Estimated at 200 words a minute, excluding metadata and fenced code.")
        if analysis.totalTasks > 0 {
          LabeledContent("Tasks", value: "\(analysis.checkedTasks) of \(analysis.totalTasks) complete")
          ProgressView(value: Double(analysis.checkedTasks), total: Double(analysis.totalTasks))
            .accessibilityLabel("Completed tasks")
        }
        if !analysis.headings.isEmpty {
          Menu("Page headings", systemImage: "list.bullet.indent") {
            if let jumpToHeading {
              ForEach(analysis.headings.indices, id: \.self) { i in
                let item = analysis.headings[i]
                Button(item.title) { jumpToHeading(item.title) }
              }
              Divider()
            }
            Button("Copy table of contents") { copy(analysis.tableOfContents) }
          }
        }
        if !analysis.cards.isEmpty {
          Button("Review \(analysis.cards.count) flashcards", systemImage: "rectangle.on.rectangle") { reviewing = true }
          if analysis.totalCards > analysis.cards.count {
            Text("Showing the first \(analysis.cards.count) of \(analysis.totalCards) cards.").font(.caption)
          }
        } else {
          Text("Write Question::Answer on a line to make a flashcard.").font(.caption).foregroundStyle(.secondary)
        }
      }
      Menu("Writing actions", systemImage: "character.cursor.ibeam") {
        ForEach(PluginWritingAction.allCases, id: \.self) { action in
          Button(action.rawValue) { prepare(action) }
        }
      }
      Button("Convert copied spreadsheet", systemImage: "tablecells") {
        do {
          tableOutput = try PluginSpreadsheet.markdown(NSPasteboard.general.string(forType: .string) ?? "")
          conversionError = nil
        } catch { conversionError = error.localizedDescription }
      }
      if let conversionError { Text(conversionError).font(.caption).foregroundStyle(.secondary) }
      Button("Obsidian plugin directory", systemImage: "puzzlepiece.extension") { browsing = true }
    }
    .task(id: Source(note: note, text: markdown)) {
      // Debounce on the open inspector. Cancel work for an older version as soon as typing resumes.
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      let input = markdown
      let task = Task.detached(priority: .utility) { PluginNoteInsights(body: NoteFiles.body(input)) }
      let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
      guard !Task.isCancelled else { return }
      analysis = result
    }
    .onChange(of: note) { _, _ in analysis = nil; reviewing = false }
    .sheet(isPresented: $reviewing) { if let analysis { PluginCardReview(cards: analysis.cards) } }
    .sheet(isPresented: Binding(get: { tableOutput != nil }, set: { if !$0 { tableOutput = nil } })) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Markdown table").font(.headline)
        ScrollView([.horizontal, .vertical]) { Text(verbatim: tableOutput ?? "").font(.body.monospaced()).textSelection(.enabled) }
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        HStack {
          Button("Close") { tableOutput = nil }.keyboardShortcut(.cancelAction)
          Spacer()
          Button("Copy Markdown") { if let tableOutput { copy(tableOutput) }; tableOutput = nil }
          if let insertMarkdown {
            Button("Insert table") { if let tableOutput { insertMarkdown(tableOutput) }; tableOutput = nil }
          }
        }
      }.padding(20).frame(width: 480, height: 300)
    }
    .sheet(item: $rewrite) { item in
      VStack(alignment: .leading, spacing: 12) {
        Text(item.action.rawValue).font(.headline)
        Text("Preview").font(.caption).foregroundStyle(.secondary)
        ScrollView { Text(verbatim: NoteFiles.body(item.updated)).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading) }
        HStack {
          Button("Cancel") { rewrite = nil }.keyboardShortcut(.cancelAction)
          Spacer()
          Button("Copy Markdown") { copy(item.updated); rewrite = nil }
          if let replaceBody {
            Button("Apply to note") {
              if !replaceBody(item.original, item.updated) { conversionError = "The note changed. Run the action again." }
              rewrite = nil
            }.keyboardShortcut(.defaultAction)
          }
        }
      }.padding(22).frame(width: 500, height: 370)
    }
    .sheet(isPresented: $browsing) { PluginDirectory(note: note) }
  }
  private func prepare(_ action: PluginWritingAction) {
    // Keep a single user-triggered preview bounded on slower machines.
    guard markdown.utf8.count <= 524_288 else { conversionError = "Writing actions support notes up to 512 KiB."; return }
    var aliases: [String: String] = [:]
    if action == .emoji {
      guard let file = Bundle.main.url(forResource: "emoji-aliases", withExtension: "json", subdirectory: "Obsidian"),
            let data = try? Data(contentsOf: file),
            let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
        conversionError = "The emoji catalog could not be loaded."; return
      }
      aliases = decoded
    }
    let updated = action.transform(note: markdown, emoji: aliases)
    guard !updated.utf8.elementsEqual(markdown.utf8) else { conversionError = "No matching text on this page."; return }
    rewrite = Rewrite(action: action, original: markdown, updated: updated)
    conversionError = nil
  }

  private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }
}

private struct PluginCardReview: View {
  let cards: [PluginNoteInsights.Card]
  @Environment(\.dismiss) private var dismiss
  @State private var index = 0
  @State private var revealed = false

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Flashcards").font(.headline)
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if cards.indices.contains(index) {
        Text("Card \(index + 1) of \(cards.count)").font(.caption).foregroundStyle(.secondary)
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: cards[index].question).font(.title2.weight(.medium))
            if revealed { Divider(); Text(verbatim: cards[index].answer).textSelection(.enabled) }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
        HStack {
          Button("Previous") { index -= 1; revealed = false }.disabled(index == 0)
          Spacer()
          Button(revealed ? (index == cards.count - 1 ? "Finish" : "Next card") : "Reveal answer") {
            if revealed { index += 1; revealed = false } else { revealed = true }
          }.keyboardShortcut(.defaultAction)
        }
      } else {
        Text("Review complete").font(.title2)
        Spacer()
        Button("Review again") { index = 0; revealed = false }
      }
    }.padding(22).frame(width: 420, height: 290)
  }
}

private struct PluginEntry: Decodable, Identifiable {
  let id: String
  let rank: Int
  let name: String
  let description: String
  let downloads: Int
  let repo: String
  let license_label: String
  let status: String
  let action: String?
  var available: Bool { action != nil }
}

struct PluginDirectory: View {
  let note: URL?
  @Environment(\.dismiss) private var dismiss
  @State private var entries: [PluginEntry] = []
  @State private var selected: PluginEntry.ID?
  @State private var query = ""
  @State private var error: String?
  @State private var availableOnly = true
  @FocusState private var searching: Bool
  private var matches: [PluginEntry] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return entries.filter {
      (!availableOnly || $0.available) && (term.isEmpty || $0.name.localizedCaseInsensitiveContains(term)
        || $0.description.localizedCaseInsensitiveContains(term)
        || $0.action?.localizedCaseInsensitiveContains(term) == true
        || String($0.rank) == term || $0.id.localizedCaseInsensitiveContains(term))
    }
  }

  private func selectFirstMatch() {
    if !matches.contains(where: { $0.id == selected }) { selected = matches.first?.id }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Obsidian plugin directory").font(.title2.weight(.semibold))
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text("Top 200 by cumulative downloads · 7 December 2026").font(.caption).foregroundStyle(.secondary)
      HStack(spacing: 12) {
        TextField("Find a workflow or plugin", text: $query).focused($searching)
          .textFieldStyle(.roundedBorder)
        Picker("Show", selection: $availableOnly) {
          Text("In Aether (\(entries.filter(\.available).count))").tag(true)
          Text("All \(entries.count)").tag(false)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
      }
      HSplitView {
        List(matches, selection: $selected) { item in
          HStack {
            Text("\(item.rank)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 25)
            Text(item.name).lineLimit(1)
            Spacer()
            if item.available {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                .accessibilityLabel("Has a native feature")
            }
          }.tag(item.id)
        }.frame(minWidth: 218, idealWidth: 232)
        ScrollView {
        VStack(alignment: .leading, spacing: 11) {
          if let plugin = matches.first(where: { $0.id == selected }) {
            Text(plugin.name).font(.title2.bold())
            if let action = plugin.action {
              VStack(alignment: .leading, spacing: 7) {
                Label("Try it in Aether", systemImage: "cursorarrow.click.2").fontWeight(.semibold)
                Text(verbatim: action).fixedSize(horizontal: false, vertical: true)
              }
              .frame(maxWidth: .infinity, alignment: .leading).padding(12)
              .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            } else {
              Label("Directory entry only", systemImage: "info.circle")
                .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(verbatim: plugin.description)
            Text("\(plugin.downloads.formatted()) downloads · \(plugin.license_label)").foregroundStyle(.secondary)
            Text(verbatim: plugin.status.replacingOccurrences(of: "Native subset: ", with: "")).font(.callout)
            if let source = URL(string: "https://github.com/" + plugin.repo) { Link("Source repository", destination: source) }
            if let listing = URL(string: "https://obsidian.md/plugins?id=" + plugin.id) { Link("Official Obsidian listing", destination: listing) }
            if let note, NSWorkspace.shared.urlForApplication(withBundleIdentifier: "md.obsidian") != nil {
              Button("Open this note in Obsidian") {
                var target = URLComponents()
                target.scheme = "obsidian"
                target.host = "open"
                target.queryItems = [URLQueryItem(name: "path", value: note.path)]
                if let url = target.url { NSWorkspace.shared.open(url) }
              }.help("Open the note in its registered Obsidian vault. Install community plugins through Obsidian.")
            }
          } else { Text(error ?? (matches.isEmpty ? "No matching plugins" : "Select a plugin")).foregroundStyle(.secondary) }
          Spacer()
        }.padding(12).frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
        }
      }
      Label("Native tools cover selected features. The directory never runs plugin code.", systemImage: "checkmark.shield")
        .font(.callout).foregroundStyle(.secondary)
    }
    .padding(18).frame(minWidth: 575, idealWidth: 690, minHeight: 380, idealHeight: 455)
    .task {
      do {
        guard let url = Bundle.main.url(forResource: "top-200", withExtension: "json", subdirectory: "Obsidian")
        else { throw CocoaError(.fileNoSuchFile) }
        entries = try JSONDecoder().decode([PluginEntry].self, from: Data(contentsOf: url))
        selectFirstMatch()
        searching = true
      } catch { self.error = "The bundled plugin directory could not be loaded." }
    }
    .onChange(of: query) { selectFirstMatch() }
    .onChange(of: availableOnly) { selectFirstMatch() }
  }
}
