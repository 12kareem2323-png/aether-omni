import SwiftUI

extension PageCover: LocalDecoration {
  static let storageKey = "covers"
  var isValid: Bool { true }

  /// A light illustration for a folder tile only. It never becomes a page
  /// cover unless the user makes an explicit choice. Avoid Swift's randomly
  /// seeded hash so thumbnails don't change every time the app opens.
  static func folderThumbnail(_ name: String, theme: NoteTheme?) -> Self {
    let hash = name.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
    let start = switch StudioLook(preset: theme).motif {
    case .orbit: 0
    case .drafting: 5
    case .ridge: 2
    case .blossom: 3
    case .sunset: 1
    case .water: 6
    }
    return pictures[((hash &+ start) & Int.max) % pictures.count]
  }
}

typealias PageCovers = DecorationLibrary<PageCover>

extension DecorationLibrary where Value == PageCover {
  func art(for page: URL) -> PageCover? {
    let selection = self[page] ?? self[page.deletingLastPathComponent()]
    return selection == .plain ? nil : selection
  }
}

struct CoverChooser: View {
  @ObservedObject var session: NotesSession
  let target: EmblemTarget
  @State private var selection: PageCover?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.notebookReduceMotion) private var reduced

  init(session: NotesSession, target: EmblemTarget) {
    self.session = session
    self.target = target
    _selection = State(initialValue: session.covers[target.id])
  }

  private var inherited: PageCover? {
    target.folder ? nil : session.covers[target.id.deletingLastPathComponent()]
  }
  private var look: StudioLook { session.vaultStyle.look }

  var body: some View {
    let name = target.folder ? target.id.lastPathComponent :
      session.indexedNote(target.id)?.title ?? target.id.deletingPathExtension().lastPathComponent
    let preview = selection ?? inherited
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label(target.folder ? "Folder cover" : "Page cover", systemImage: "photo.on.rectangle")
          .font(.system(size: 20, weight: .bold, design: look.design))
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Apply") {
          session.covers.set(selection, for: target.id)
          dismiss()
        }.keyboardShortcut(.defaultAction)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ZStack(alignment: .bottomLeading) {
            if let preview, preview != .plain {
              CoverBand(picture: preview)
                .id(preview).transition(reduced ? .identity : .opacity)
            } else {
              look.paper
              ThemeIllustration(look: look)
                .frame(maxWidth: .infinity, alignment: .trailing).opacity(0.24)
            }
            Label(name, systemImage: target.folder ? "folder.fill" : "doc.text")
              .font(.system(size: 14, weight: .semibold, design: look.design))
              .lineLimit(1).padding(.horizontal, 13).padding(.vertical, 8)
              .background(.regularMaterial, in: Capsule()).padding(12)
          }.frame(height: 110).clipShape(look.tile(15))
          HStack {
            if target.folder {
              resetButton("Reset folder", action: nil)
            } else {
              resetButton("Use folder setting", action: nil)
              if let inherited, inherited != .plain {
                Text(inherited.title).foregroundStyle(.secondary).lineLimit(1).font(.callout)
              }
            }
            Spacer(minLength: 4)
            resetButton("No cover", action: .plain)
          }
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 13) {
            ForEach(PageCover.pictures) { picture in
              let selected = selection == picture
              Button { choose(picture) } label: {
                VStack(alignment: .leading, spacing: 6) {
                  CoverBand(picture: picture).frame(height: 60)
                    .clipShape(look.tile(10)).padding(3)
                    .overlay { look.tile(13).strokeBorder(selected ? look.accent : .clear, lineWidth: 2) }
                  HStack(spacing: 4) {
                    Text(picture.title).lineLimit(1)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(look.accent) }
                  }.font(.callout.weight(.medium)).padding(.horizontal, 5)
                }.contentShape(Rectangle())
              }.accessibilityLabel(picture.title).accessibilityAddTraits(selected ? .isSelected : [])
                .buttonStyle(.plain)
            }
          }
        }.padding(.trailing, 4)
      }
      Text(target.folder ? "Applies to this folder’s notes on this Mac. Individual page covers stay in place." :
        "Saved on this Mac. Your Markdown stays unchanged.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(20)
    .frame(minWidth: 450, idealWidth: 538, maxWidth: 650, minHeight: 330, idealHeight: 590, maxHeight: 680)
    .background { WorkspaceBackdrop() }
  }

  private func choose(_ value: PageCover?) {
    withAnimation(reduced ? nil : .smooth(duration: 0.28)) { selection = value }
  }

  private func resetButton(_ label: String, action: PageCover?) -> some View {
    Button { choose(action) } label: {
      HStack(spacing: 5) {
        Image(systemName: selection == action ? "checkmark.circle.fill" : "circle")
        Text(label)
      }
    }.buttonStyle(StudioActionStyle(small: true)).accessibilityAddTraits(selection == action ? .isSelected : [])
  }
}

struct CoverBand: View {
  let picture: PageCover
  @Environment(\.notebookReduceMotion) private var reduced
  @State private var hovered = false
  var body: some View {
    CoverArt(picture: picture, drift: !reduced && hovered ? 1 : 0)
      .contentShape(Rectangle())
      .onHover { hovered = $0 }
      .animation(reduced ? nil : .spring(duration: 0.74, bounce: 0.12), value: hovered)
  }
}

struct EditCoverButton: View {
  @ObservedObject var session: NotesSession
  let note: URL
  var body: some View {
    let hasCover = session.covers.art(for: note) != nil
    Button(hasCover ? "Change cover" : "Add cover", systemImage: "photo.on.rectangle") {
      session.coverTarget = EmblemTarget(id: note, folder: false)
    }.help(hasCover ? "Change or remove the cover" : "Add a cover to this note")
  }
}
