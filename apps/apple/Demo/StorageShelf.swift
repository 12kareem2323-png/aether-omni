import AppKit
import SwiftUI

struct StorageShelf: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.notebookReduceMotion) private var reduced
  @State private var roots = [StorageProvider.Location]()
  @State private var stored = LinkedNotebook.all()
  @State private var transferring = false
  @State private var includeAssets = false
  @State private var pending: NotebookTransfer?
  @State private var comparison: NotebookComparison?
  @State private var combining = false
  @State private var location: URL?
  @State private var previousPath: String?
  @State private var busy = false
  @State private var problem = ""
  @State private var operation: Task<Void, Never>?
  @State private var justCopied: URL?
  @State private var dropActive = false
  @State private var typedPath = ""
  @State private var discovering = true

  private var look: StudioLook { session.vaultStyle.look }
  private var provider: StorageProvider {
    location.map { StorageProvider.source(of: $0, in: roots) } ?? .other
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 11) {
        Image(systemName: "externaldrive.badge.icloud").font(.title2).foregroundStyle(look.accent)
          .frame(width: 44, height: 44).background(look.accent.opacity(0.12), in: look.tile(14))
        VStack(alignment: .leading, spacing: 2) {
          Text("Linked folders").font(.system(size: 21, weight: .semibold, design: look.design))
          Text(session.vault?.lastPathComponent ?? "Pick a notebook").font(.callout)
            .foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(prominent: true))
          .keyboardShortcut(.cancelAction).disabled(busy)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          if let copied = justCopied {
            Label("Copy ready", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(look.accent)
            Text(copied.path).font(.callout).textSelection(.enabled)
            Text("Your original is still open. Switch to the copy to work there. Check the sync app in Finder for upload progress.")
            HStack {
              Button("Show copy in Finder") { NSWorkspace.shared.activateFileViewerSelecting([copied]) }
              Button("Open copy") { open(copied) }.buttonStyle(StudioActionStyle(prominent: true, small: true))
            }
          } else if let comparison {
            reviewChanges(comparison)
          } else if let pending, let location {
            review(pending, directory: location)
          } else {
            StudioTabs(items: [false,true], selected: $transferring,
                       title: { $0 ? "Copy this notebook" : "Link a folder" })
              .disabled(busy || session.vault == nil)
            if transferring {
              Text("Make a new copy of your Markdown notes. Choose a destination to review the files first.")
              Toggle("Include images, PDFs and whiteboards from _assets, plus canvas files", isOn: $includeAssets)
                .toggleStyle(.checkbox).disabled(busy)
            } else {
              Text("Choose a notebook folder or create one in Finder. Use Keep Downloaded or Available Offline in the desktop sync app first.")
            }
            VStack(spacing: 3) {
              ForEach(StorageProvider.allCases) { service in
                providerRow(service)
              }
            }.padding(8).modifier(StudioSurface(radius: 18)).disabled(busy || discovering)
            HStack(spacing: 9) {
              Image(systemName: "folder.badge.plus").foregroundStyle(look.accent)
              TextField("Drop a folder or paste its path", text: $typedPath).textFieldStyle(.plain)
                .onSubmit { inspectPath() }.accessibilityLabel("Local folder path")
              Button("Review") { inspectPath() }
                .buttonStyle(StudioActionStyle(small: true)).disabled(typedPath.isEmpty)
            }.padding(.horizontal, 12).padding(.vertical, 9)
              .background(look.accent.opacity(dropActive ? 0.14 : 0.05), in: look.tile(14))
              .overlay {
                look.tile(14).strokeBorder(look.accent.opacity(dropActive ? 0.9 : 0.38),
                  style: StrokeStyle(lineWidth: dropActive ? 1.7 : 1, dash: [5, 4])).allowsHitTesting(false)
              }
              .animation(reduced ? nil : .easeInOut(duration: 0.15), value: dropActive)
              .disabled(busy || discovering)
              .dropDestination(for: URL.self) { urls, _ in
                guard !busy, !discovering, urls.count == 1, let item = urls.first,
                      item.isFileURL, let local = NotebookTransfer.localPath(item.absoluteString) else {
                  problem = "Drop one folder from Finder."
                  return false
                }
                typedPath = local.path
                inspect(local)
                return true
              } isTargeted: { dropActive = $0 }
            if !transferring && !stored.isEmpty {
              Text("Saved on this Mac").font(.headline)
              ForEach(stored) { item in
                HStack {
                  Button {
                    do {
                      let root = try item.resolve()
                      inspect(root, prior: item.path)
                    } catch { problem = error.localizedDescription }
                  } label: {
                    HStack {
                      Image(systemName: item.provider.symbol).foregroundStyle(look.accent).frame(width: 24)
                      VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).lineLimit(1).font(.body.weight(.medium))
                        Text(item.provider.rawValue + " · " + URL(fileURLWithPath: item.path).deletingLastPathComponent().lastPathComponent)
                          .lineLimit(1).font(.caption).foregroundStyle(.secondary)
                      }
                      Spacer()
                      if session.vault?.path == item.path { Text("Open").font(.caption).foregroundStyle(look.accent) }
                    }.contentShape(Rectangle())
                  }.help(item.path)
                  Button("Forget shortcut", systemImage: "minus.circle") { forget(item) }
                    .labelStyle(.iconOnly).help("Forget this shortcut on this Mac. Files stay in their folder.")
                }.buttonStyle(.plain).padding(7).disabled(busy)
              }
            }
          }
          Label("Your provider handles sign-in and syncing. A linked folder can sync anything saved inside it, including new recordings. Keep backups and avoid editing on two devices at once.",
                systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(3)
      }
      if busy {
        HStack {
          ProgressView().controlSize(.small)
          Text(combining ? "Checking notes…" : pending == nil ? "Checking files…" : "Copying files…")
          Spacer()
          Button("Cancel") { operation?.cancel() }
        }
      }
      if !problem.isEmpty {
        Label(problem, systemImage: "exclamationmark.triangle").font(.callout)
          .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      }
    }
    .foregroundStyle(look.ink).padding(20)
    .frame(width: 530, height: min(616, max(395, (NSScreen.main?.visibleFrame.height ?? 720) - 124)))
    .background { WorkspaceBackdrop() }
    .animation(reduced ? nil : .snappy(duration: 0.25), value: pending != nil)
    .animation(reduced ? nil : .snappy(duration: 0.25), value: transferring)
    .interactiveDismissDisabled(busy)
    .task {
      roots = await Task.detached(priority: .userInitiated) { StorageProvider.locations() }.value
      discovering = false
      guard !Task.isCancelled, let url = session.storageCandidate else { return }
      session.storageCandidate = nil
      inspect(url)
    }
    .onDisappear { operation?.cancel() }
  }

  private func providerRow(_ service: StorageProvider) -> some View {
    let matches = roots.filter { $0.provider == service }
    let tint: Color = switch service {
    case .oneDrive: .blue
    case .google: .green
    case .iCloud: .cyan
    case .dropbox: .indigo
    case .other: look.accent
    }
    return HStack(spacing: 10) {
      Image(systemName: service.symbol).font(.body).foregroundStyle(tint).frame(width: 31,height: 31)
        .background(tint.opacity(0.12), in: look.tile(10))
      Text(service.rawValue).font(.body.weight(.medium))
      Spacer()
      if matches.isEmpty, let link = service.help {
        Link("Set up ↗", destination: link).help("Open provider setup in your browser")
      }
      if matches.count > 1 {
        Menu("Choose account") {
          ForEach(matches) { root in
            Button(root.folder.lastPathComponent) { choose(root) }
          }
        }.fixedSize().menuStyle(.borderlessButton).accessibilityLabel("Choose \(service.rawValue) account")
      } else {
        Button(service == .other || matches.isEmpty ? "Browse…" : "Choose folder…") { choose(matches.first) }
          .buttonStyle(StudioActionStyle(small: true))
          .accessibilityLabel(service == .other ? "Browse for another folder" : "Choose a \(service.rawValue) folder")
      }
    }.padding(.horizontal, 7).padding(.vertical, 5)
  }

  @ViewBuilder private func review(_ transfer: NotebookTransfer, directory: URL) -> some View {
    Label(transferring ? "Review copy" : "Open notebook", systemImage: provider.symbol)
      .font(.headline).foregroundStyle(look.accent)
    Text(directory.path).textSelection(.enabled).font(.callout)
    if transferring {
      Text("A new folder will contain \(transfer.notes) Markdown files and \(transfer.files.count - transfer.notes) other files (\(ByteCountFormatter.string(fromByteCount: transfer.bytes, countStyle: .file))). The provider may upload them as soon as you choose Copy.")
      Text("Excludes hidden files, recordings, .assets folders and shortcuts. Links to excluded files may stop working in the copy.")
        .font(.caption).foregroundStyle(.secondary)
      if !includeAssets { Text("Drawings and pictures stay in the original.").font(.callout) }
      DisclosureGroup("Review files") {
        LazyVStack(alignment: .leading, spacing: 4) {
          ForEach(transfer.files, id: \.path) { file in
            Label(file.path, systemImage: file.asset ? "paperclip" : "doc.text")
              .font(.callout).lineLimit(2).truncationMode(.middle)
          }
        }.padding(.vertical, 4)
      }
    } else {
      Text("\(transfer.notes) Markdown files. Changes you make will be saved directly in this folder.")
      Text("The full-text search index stays in this Mac’s cache. Forgetting a shortcut keeps your files.")
        .font(.callout).foregroundStyle(.secondary)
    }
    HStack {
      Button("Back") { pending = nil; location = nil; problem = "" }
      if !transferring, let source = session.vault, source.path != directory.path {
        Button("Compare notes…") { compare(source, directory) }
          .help("Look for different Markdown files without changing either notebook.")
      }
      Spacer()
      Button(transferring ? "Copy to new folder" : "Link and open") {
        if transferring { copy(transfer, to: directory) } else { open(directory) }
      }.buttonStyle(StudioActionStyle(prominent: true))
    }.disabled(busy)
  }

  @ViewBuilder private func reviewChanges(_ plan: NotebookComparison) -> some View {
    Label("Compare notes", systemImage: "doc.on.doc").font(.headline).foregroundStyle(look.accent)
    Text("Here is \(plan.here.source.path)\nOther is \(plan.there.source.path)")
      .font(.callout).textSelection(.enabled)
    Text("\(plan.unchanged) identical · \(plan.changes.count) different")
      .font(.headline)
    if !plan.changes.isEmpty {
      Text("The combined folder will keep \(plan.total) notes. When two versions differ, the second file gets “(other)” in its name. Both originals stay where they are.")
      Label("Only Markdown files are copied. Images, boards and recordings stay behind. Check links in the new folder.", systemImage: "paperclip")
        .font(.callout).foregroundStyle(.secondary)
      Text("A synced destination can upload these notes.").font(.callout)
    }
    HStack {
      Button("Back") { comparison = nil; problem = "" }
      Spacer()
      if !plan.changes.isEmpty {
        Button("Save combined copy…") { saveCombined(plan) }.buttonStyle(StudioActionStyle(prominent: true))
      }
    }.disabled(busy)
    LazyVStack(alignment: .leading, spacing: 9) {
      ForEach(plan.changes) { change in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text(change.difference.rawValue)
            .font(.caption.weight(.semibold))
            .foregroundStyle(change.alternate == nil ? look.ink : look.accent)
            .frame(width: 92, alignment: .leading)
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: change.path)
            if let alternate = change.alternate {
              Label(alternate, systemImage: "arrow.turn.down.right").font(.callout).foregroundStyle(.secondary)
            }
          }.textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Divider()
      }
    }
  }

  private func compare(_ here: URL, _ other: URL) {
    guard !busy, canSwitch, session.save() else { problem = session.error ?? StorageIssue.busy.localizedDescription; return }
    problem = ""; busy = true; combining = true
    operation = Task {
      defer { busy = false; combining = false }
      let task = Task.detached(priority: .userInitiated) { try NotebookComparison(here, with: other) }
      do {
        let plan = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation()
        comparison = plan
      } catch is CancellationError { }
      catch { problem = error.localizedDescription }
    }
  }

  private func saveCombined(_ plan: NotebookComparison) {
    guard !busy, canSwitch, session.vault == plan.here.source, session.save() else {
      problem = session.error ?? StorageIssue.busy.localizedDescription
      return
    }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = "Save combined copy"
    panel.message = "Choose a location outside both notebooks. A new folder will be created."
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    problem = ""; busy = true
    let locations = roots
    operation = Task {
      defer { busy = false }
      let task = Task.detached(priority: .userInitiated) {
        let destination = try NotebookTransfer.checkFolder(folder, locations: locations, destination: true)
        return try plan.combine(in: destination)
      }
      do {
        let url = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        justCopied = url
        previousPath = nil
        try remember(url)
      } catch is CancellationError { }
      catch { problem = error.localizedDescription }
    }
  }

  private func choose(_ root: StorageProvider.Location?) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = root?.folder
    panel.prompt = "Review"
    panel.message = transferring ? "Choose where to create a new copy." : "Choose the folder for this notebook."
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    if let root {
      let path = NoteFiles.canonical(folder).path
      guard path == root.folder.path || path.hasPrefix(root.folder.path + "/") else {
        problem = StorageIssue.mismatch.localizedDescription
        return
      }
    }
    inspect(folder)
  }

  private func inspectPath() {
    guard !discovering, let folder = NotebookTransfer.localPath(typedPath) else {
      problem = "Use an absolute path on this Mac or drop a folder from Finder."
      return
    }
    inspect(folder)
  }

  private var canSwitch: Bool {
    let speech = QuickDictation.shared
    return !LectureCapture.shared.occupied && !speech.busy && speech.state != .review
  }

  private func inspect(_ url: URL, prior: String? = nil) {
    guard !busy, canSwitch else { problem = StorageIssue.busy.localizedDescription; return }
    guard session.save() else { problem = session.error ?? "Save the current note first."; return }
    let original = session.vault
    let copying = transferring, assets = includeAssets, locations = roots
    problem = ""; busy = true
    previousPath = prior
    operation = Task {
      defer { busy = false }
      let task = Task.detached(priority: .userInitiated) {
        let destination = try NotebookTransfer.checkFolder(url, locations: locations, destination: copying)
        let source = copying ? original ?? destination : destination
        guard !copying || (source.path != destination.path && !destination.path.hasPrefix(source.path + "/")) else {
          throw StorageIssue.nested
        }
        let plan = try NotebookTransfer.review(source, assets: copying && assets)
        if copying && plan.notes == 0 { throw StorageIssue.empty }
        return (destination, plan)
      }
      do {
        let result = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation()
        location = result.0
        pending = result.1
      } catch is CancellationError { }
      catch { problem = error.localizedDescription }
    }
  }

  private func copy(_ transfer: NotebookTransfer, to directory: URL) {
    guard !busy, session.vault == transfer.source, canSwitch else { problem = StorageIssue.busy.localizedDescription; return }
    problem = ""; busy = true
    operation = Task {
      defer { busy = false }
      let task = Task.detached(priority: .userInitiated) { try transfer.copy(to: directory) }
      do {
        let destination = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        justCopied = destination
        try remember(destination)
      } catch is CancellationError { }
      catch { problem = error.localizedDescription }
    }
  }

  private func remember(_ folder: URL) throws {
    let item = LinkedNotebook(folder, provider: StorageProvider.source(of: folder, in: roots))
    stored = [item] + stored.filter { $0.path != item.path && $0.path != previousPath }
    try LinkedNotebook.save(stored)
    session.linkedFolderPaths = Set(stored.map(\.path))
  }
  private func forget(_ item: LinkedNotebook) {
    do {
      try LinkedNotebook.save(stored.filter { $0.path != item.path })
      stored = LinkedNotebook.all()
      session.linkedFolderPaths = Set(stored.map(\.path))
      if UserDefaults.standard.string(forKey: "AetherNotes.lastVault") == item.path {
        UserDefaults.standard.removeObject(forKey: "AetherNotes.lastVault")
      }
    } catch { problem = error.localizedDescription }
  }
  private func open(_ folder: URL) {
    guard canSwitch else { problem = StorageIssue.busy.localizedDescription; return }
    do {
      try remember(folder)
      session.openVault(folder)
      if session.vault?.path == folder.path { dismiss() }
      else { problem = session.error ?? StorageIssue.unavailable.localizedDescription }
    } catch { problem = error.localizedDescription }
  }
}
