import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct AetherNotesApp: App {
  @StateObject private var session = NotesSession()
  @NSApplicationDelegateAdaptor(NotesAppDelegate.self) private var appDelegate

  var body: some Scene {
    Window("Aether Omni", id: "notes") {
      NotesWorkspace(session: session)
        .onAppear {
          appDelegate.session = session
          session.start()
        }
        .onDisappear { _ = session.save() }
        .frame(minWidth: 740, minHeight: 470)
    }
    .defaultSize(width: 1160, height: 740)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("New Note", systemImage: "square.and.pencil") { session.newNote() }
          .keyboardShortcut("n")
          .disabled(session.vault == nil)
      }
      CommandGroup(after: .saveItem) {
        Button("Save Note", systemImage: "checkmark") { _ = session.save() }
          .keyboardShortcut("s")
          .disabled(session.note == nil)
        Button(session.isEditing ? "Read Note" : "Edit Note") {
          if !session.isEditing || session.save() { session.isEditing.toggle() }
        }
        .keyboardShortcut("e")
        .disabled(session.note == nil)
      }
    }
  }
}

@MainActor
final class NotesAppDelegate: NSObject, NSApplicationDelegate {
  weak var session: NotesSession?

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    session?.save() == false ? .terminateCancel : .terminateNow
  }
}

private struct NotesWorkspace: View {
  @ObservedObject var session: NotesSession
  @State private var showFilePicker = false
  @State private var requestURL = false
  @State private var requestFolder = false
  @State private var address = ""
  @State private var folderName = ""
  @State private var importing = false
  @FocusState private var editorFocused: Bool

  var body: some View {
    NavigationSplitView {
      sidebar.navigationSplitViewColumnWidth(min: 155, ideal: 195, max: 270)
    } content: {
      noteList.navigationSplitViewColumnWidth(min: 205, ideal: 265, max: 365)
    } detail: {
      detail
    }
    .navigationSplitViewStyle(.balanced)
    .toolbar {
      ToolbarItemGroup {
        Button("New Note", systemImage: "square.and.pencil") { session.newNote() }
          .help("New Note (⌘N)")
          .disabled(session.vault == nil)
        Menu("Import", systemImage: "square.and.arrow.down") {
          Button("Import Files…") { showFilePicker = true }
          Button("Import Web Page…") {
            address = ""
            requestURL = true
          }
        }
        .help("Import into the selected folder")
        .disabled(session.vault == nil || importing)
        if session.note != nil {
          Button(
            session.isEditing ? "Read" : "Edit",
            systemImage: session.isEditing ? "doc.plaintext" : "pencil"
          ) {
            if !session.isEditing || session.save() { session.isEditing.toggle() }
          }
          .help("Switch between reading and editing (⌘E)")
        }
      }
    }
    .fileImporter(
      isPresented: $showFilePicker, allowedContentTypes: [.item], allowsMultipleSelection: true
    ) { result in
      switch result {
      case .success(let urls): importItems(urls)
      case .failure(let failure): session.error = failure.localizedDescription
      }
    }
    .alert("Import Web Page", isPresented: $requestURL) {
      TextField("https://", text: $address)
      Button("Import") {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
          ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil
        else {
          session.error = "Enter a complete HTTP or HTTPS address."
          return
        }
        importItems([url])
      }
      Button("Cancel", role: .cancel) {}
    }
    .alert("New Folder", isPresented: $requestFolder) {
      TextField("Folder name", text: $folderName)
      Button("Create") { session.newFolder(folderName) }
      Button("Cancel", role: .cancel) {}
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let error = session.error {
        HStack(spacing: 12) {
          Label(error, systemImage: "exclamationmark.circle").font(.callout)
          Spacer()
          if session.isDirty {
            Button("Save a Copy") { session.saveCopy() }
            Button("Retry Save") { _ = session.save() }
          } else {
            Button("Dismiss") { session.error = nil }
          }
        }.padding(12).background(.regularMaterial)
      }
    }
  }

  private var sidebar: some View {
    let selection = Binding<URL?>(
      get: { session.folder ?? session.vault },
      set: { session.showFolder($0 == session.vault ? nil : $0) })
    return List(selection: selection) {
      Section("Workspace") {
        if let vault = session.vault {
          Label("All Notes", systemImage: "note.text").tag(vault)
          ForEach(session.catalog.folders) { folder in
            Label(folder.title, systemImage: "folder")
              .padding(.leading, CGFloat(min(folder.depth, 5)) * 13)
              .tag(folder.url)
          }
        }
      }
    }
    .listStyle(.sidebar)
    .navigationTitle(session.vault?.lastPathComponent ?? "Aether Omni")
    .safeAreaInset(edge: .bottom, spacing: 0) {
      HStack {
        Button("Open Vault", systemImage: "folder") { chooseVault() }
        Spacer()
        Button("New Folder", systemImage: "folder.badge.plus") {
          folderName = ""
          requestFolder = true
        }
        .labelStyle(.iconOnly)
        .help("Create a folder")
        .disabled(session.vault == nil)
      }
      .buttonStyle(.borderless)
      .padding(12)
      .background(.bar)
    }
  }

  private var noteList: some View {
    let selection = Binding<URL?>(
      get: { session.note },
      set: { if let url = $0 { session.openNote(url) } })
    return VStack(spacing: 0) {
      HStack {
        TextField("Find a note", text: $session.search)
          .textFieldStyle(.roundedBorder)
          .accessibilityLabel("Find a note")
        Button("Refresh", systemImage: "arrow.clockwise") { session.refresh() }
          .labelStyle(.iconOnly)
          .help("Refresh notes from disk")
          .buttonStyle(.borderless)
      }
      .padding(9)
      List(session.visibleNotes, selection: selection) { note in
        VStack(alignment: .leading, spacing: 4) {
          Text(note.title).font(.headline).lineLimit(1)
          if !note.summary.isEmpty {
            Text(note.summary).font(.callout).lineLimit(1).foregroundStyle(.secondary)
          }
        }
        .padding(.vertical, 5)
        .tag(note.url)
      }
      .listStyle(.inset(alternatesRowBackgrounds: false))
      .overlay {
        if session.visibleNotes.isEmpty {
          ContentUnavailableView(
            session.search.isEmpty ? "No notes yet" : "No matching notes", systemImage: "note.text")
        }
      }
      if importing {
        ProgressView("Importing…").controlSize(.small).padding(9)
      }
    }
    .navigationTitle(session.folder?.lastPathComponent ?? "All Notes")
    .dropDestination(for: URL.self) { urls, _ in
      guard !urls.isEmpty, !importing, session.vault != nil else { return false }
      importItems(urls)
      return true
    }
  }

  @ViewBuilder private var detail: some View {
    if let note = session.note {
      VStack(spacing: 0) {
        HStack {
          Text(session.title).font(.subheadline.weight(.semibold)).lineLimit(1)
          Spacer()
          Text(session.isDirty ? "Unsaved edits" : "Saved locally")
            .font(.caption).foregroundStyle(.secondary)
          Button("Show in Finder", systemImage: "arrow.up.forward.app") {
            NSWorkspace.shared.activateFileViewerSelecting([note])
          }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
          .help("Show note in Finder")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        Divider()
        if session.isEditing {
          TextEditor(text: Binding(get: { session.text }, set: { session.changeText($0) }))
            .font(.system(.body, design: .monospaced))
            .padding(20)
            .accessibilityLabel("Markdown note editor")
            .focused($editorFocused)
            .onAppear { editorFocused = true }
            .id(note)
        } else {
          MarkdownPage(source: session.text, note: note, title: session.title)
        }
      }
    } else {
      ContentUnavailableView {
        Label("Open a note", systemImage: "doc.text")
      } description: {
        Text("Choose a page from the list or create a new one.")
      } actions: {
        Button("New Note") { session.newNote() }.disabled(session.vault == nil)
      }
    }
  }

  private func chooseVault() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "Open Vault"
    if panel.runModal() == .OK, let folder = panel.url { session.openVault(folder) }
  }

  private func importItems(_ urls: [URL]) {
    guard !urls.isEmpty, !importing else { return }
    importing = true
    Task {
      let messages = await session.importURLs(urls)
      if !messages.isEmpty { session.error = messages.joined(separator: "\n") }
      importing = false
    }
  }
}

private struct MarkdownPage: View {
  let source: String
  let note: URL
  let title: String

  var body: some View {
    let content = NoteFiles.body(source)
    let lines = content.components(separatedBy: "\n")
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        if !lines.contains(where: { $0.hasPrefix("# ") }) {
          Text(title).font(.system(size: 34, weight: .bold))
            .accessibilityAddTraits(.isHeader)
        }
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
          row(line.trimmingCharacters(in: .newlines))
        }
      }
      .textSelection(.enabled)
      .frame(maxWidth: 680, alignment: .leading)
      .padding(.horizontal, 32)
      .padding(.vertical, 30)
      .frame(maxWidth: .infinity)
    }
    .id(note)
  }

  @ViewBuilder private func row(_ line: String) -> some View {
    if line.hasPrefix("# ") {
      formatted(String(line.dropFirst(2))).font(.system(size: 34, weight: .bold))
        .accessibilityAddTraits(.isHeader)
    } else if let heading = line.firstMatch(of: /^#{2,6} (.+)$/) {
      formatted(String(heading.output.1)).font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader).padding(.top, 4)
    } else if line.hasPrefix("> ") {
      formatted(String(line.dropFirst(2)))
        .padding(.horizontal, 12).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
    } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
      formatted("•  " + line.dropFirst(2))
    } else if line.isEmpty {
      Spacer().frame(height: 1)
    } else {
      formatted(line)
    }
  }

  private func formatted(_ text: String) -> Text {
    guard
      let styled = try? AttributedString(
        markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    else { return Text(text) }
    return Text(styled)
  }
}
