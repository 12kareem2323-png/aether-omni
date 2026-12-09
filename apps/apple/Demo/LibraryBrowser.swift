import SwiftUI

struct LibraryFolderBranch: Identifiable {
  let folder: NoteFolder
  let children: [LibraryFolderBranch]?
  var id: URL { folder.url }

  static func tree(_ folders: [NoteFolder], root: URL) -> [Self] {
    let byParent = Dictionary(grouping: folders) { $0.url.deletingLastPathComponent().path }
    func branches(in directory: URL) -> [Self] {
      (byParent[directory.path] ?? []).map { folder in
        let subfolders = branches(in: folder.url)
        return Self(folder: folder, children: subfolders.isEmpty ? nil : subfolders)
      }
    }
    return branches(in: root)
  }
}

struct LibraryBrowser: View {
  @ObservedObject var session: NotesSession
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("AetherNotes.showExcerpts") private var showExcerpts = true
  @AppStorage("AetherNotes.libraryCards") private var useCards = true

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 25) {
        HStack(alignment: .center, spacing: 14) {
          Group {
            if let emblem = session.vaultStyle.theme?.emblem { Text(emblem) }
            else { Image(systemName: session.folder == nil ? "books.vertical" : "folder") }
          }
            .font(.title2.weight(.medium)).foregroundStyle(session.vaultStyle.effectiveAccent)
            .frame(width: 52, height: 52)
            .background(session.vaultStyle.effectiveAccent.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
          VStack(alignment: .leading, spacing: 4) {
            Text(session.folder?.lastPathComponent ?? session.vault?.lastPathComponent ?? "Library")
              .font(.system(.largeTitle, design: session.vaultStyle.theme?.typeface.design ?? .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if session.isIndexing { ProgressView("Indexing notes…").controlSize(.small) }
            else { Text(session.libraryNotes.count == 1 ? "1 document" : "\(session.libraryNotes.count) documents")
              .foregroundStyle(.secondary) }
          }
          Spacer(minLength: 0)
          Button("Themes", systemImage: "paintpalette") { session.vaultTool = .styleSettings }
            .help("Choose a theme for this vault")
          Picker(
            "Library layout",
            selection: $useCards.animation(reduceMotion ? nil : .easeInOut(duration: 0.18))
          ) {
            Label("Cards", systemImage: "square.grid.2x2").tag(true)
            Label("List", systemImage: "list.bullet").tag(false)
          }
          .labelsHidden().pickerStyle(.segmented).frame(width: 93)
          .accessibilityLabel("Library layout")
        }
        .padding(16)
        .workspaceGlass(radius: 20)

        if session.search.isEmpty && !session.libraryFolders.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text(session.folder == nil ? "Folders" : "Subfolders")
              .font(.headline).accessibilityAddTraits(.isHeader)
            if useCards {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 12)], spacing: 12) {
                ForEach(session.libraryFolders) { folder in folderButton(folder) }
              }
            } else {
              ForEach(session.libraryFolders) { folder in folderButton(folder) }
            }
          }
        }

        VStack(alignment: .leading, spacing: 10) {
          Text("Documents").font(.headline).accessibilityAddTraits(.isHeader)
          if session.libraryNotes.isEmpty {
            Text(session.search.isEmpty ? "No documents in this folder." : "No matching documents.")
              .foregroundStyle(.secondary).padding(.vertical, 8)
            if session.search.isEmpty {
              Button("New Document", systemImage: "plus") { session.newNote() }
            }
          } else if useCards {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 12)], spacing: 12) {
              ForEach(session.libraryNotes) { note in noteButton(note) }
            }
          } else {
            ForEach(session.libraryNotes) { note in noteButton(note) }
          }
        }
      }
      .padding(27)
      .frame(maxWidth: 1040, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .background { WorkspaceBackdrop().ignoresSafeArea() }
  }

  private func folderButton(_ folder: NoteFolder) -> some View {
    let tint = FolderAccent.color(for: folder, in: session.catalog.folders)
    return Button {
      session.showFolder(folder.url)
    } label: {
      HStack(alignment: .center, spacing: 10) {
        Image(systemName: "folder.fill").foregroundStyle(tint)
          .symbolRenderingMode(.hierarchical)
          .frame(width: 33, height: 33)
          .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        Text(folder.title).font(.subheadline.weight(.semibold))
          .lineLimit(2).multilineTextAlignment(.leading)
        Spacer(minLength: 0)
        if !useCards {
          Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
      }
      .padding(11)
      .frame(maxWidth: .infinity, minHeight: useCards ? 67 : 47, alignment: .leading)
    }
    .buttonStyle(LibraryCardStyle(tint: tint.opacity(0.09)))
  }

  private func noteButton(_ note: NoteFile) -> some View {
    Button {
      session.openNote(note.url)
    } label: {
      if useCards {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 7) {
            WritingSymbol(symbol: note.wikiLinks.isEmpty ? "note.text" : "link",
                          tint: session.vaultStyle.effectiveAccent, size: 28)
            if session.pins.contains(note.url.path) {
              Image(systemName: "star.fill").font(.caption2).foregroundStyle(.orange).accessibilityLabel("Starred")
            }
          }
          Text(note.title).font(.system(.headline, design: session.vaultStyle.theme?.typeface.design ?? .default)).lineLimit(2)
          if showExcerpts && !note.summary.isEmpty {
            Text(note.summary).font(.callout).foregroundStyle(.secondary).lineLimit(3)
          }
          Spacer(minLength: 4)
          Text(note.modified.formatted(date: .abbreviated, time: .omitted))
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .multilineTextAlignment(.leading)
      } else {
        HStack {
          Image(systemName: session.pins.contains(note.url.path) ? "star.fill" : "doc.text")
            .foregroundStyle(session.vaultStyle.effectiveAccent)
          VStack(alignment: .leading, spacing: 2) {
            Text(note.title).font(.subheadline.weight(.medium)).lineLimit(1)
            if showExcerpts && !note.summary.isEmpty {
              Text(note.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          Spacer()
          Text(note.modified.formatted(date: .abbreviated, time: .omitted))
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(10).padding(.trailing, 34)
      }
    }
    .buttonStyle(LibraryCardStyle(tint: session.vaultStyle.theme?.paper.opacity(0.26)))
    .overlay(alignment: useCards ? .topTrailing : .trailing) {
      Button { session.previewNote = note } label: {
        Image(systemName: "eye").font(.system(size: 12, weight: .medium))
          .foregroundStyle(.primary).frame(width: 27, height: 27)
          .background(.regularMaterial, in: Circle())
          .overlay { Circle().strokeBorder(.separator.opacity(0.55)) }
      }.buttonStyle(.plain).padding(useCards ? 8 : 5)
        .accessibilityLabel("Preview \(note.title)").help("Preview \(note.title)")
    }
    .contextMenu {
      Button("Preview note", systemImage: "eye") { session.previewNote = note }
      Button(
        session.pins.contains(note.url.path) ? "Unstar Document" : "Star Document",
        systemImage: "star"
      ) {
        session.togglePin(note.url)
      }
    }
  }
}

private struct LibraryCardStyle: ButtonStyle {
  var tint: Color?
  func makeBody(configuration: Configuration) -> some View {
    CardSurface(configuration: configuration, tint: tint)
  }

  private struct CardSurface: View {
    let configuration: ButtonStyle.Configuration
    let tint: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
      configuration.label
        .workspaceGlass(radius: 13, tint: tint, interactive: !reduceMotion)
        .overlay {
          RoundedRectangle(cornerRadius: 13)
            .strokeBorder(hovered ? Color.accentColor.opacity(0.55) : .clear)
            .allowsHitTesting(false)
        }
        .scaleEffect(configuration.isPressed && !reduceMotion ? 0.982 : 1)
        .offset(y: hovered && !configuration.isPressed && !reduceMotion ? -2 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }
    }
  }
}

enum FolderAccent {
  static func color(for folder: NoteFolder, in folders: [NoteFolder]) -> Color {
    let roots = folders.filter { $0.depth == 0 }
    let index =
      roots.firstIndex { root in
        root.url.path == folder.url.path || folder.url.path.hasPrefix(root.url.path + "/")
      } ?? 0
    let shades: [Color] = [.gray, .indigo, .teal, .orange, .purple, .pink, .blue]
    return shades[index % shades.count]
  }
}
