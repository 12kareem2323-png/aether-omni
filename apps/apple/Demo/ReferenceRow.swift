import SwiftUI

/// An ordinary quote and wiki-link on disk. The buttons make opening, checking
/// evidence and undoing a generated reference accessible without editing markup.
struct ReferenceRow: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let target: NoteFile
  let block: MarkdownBlock
  let remove: () -> Void
  let edit: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var hovered = false

  var body: some View {
    let idea = block.source.hasPrefix(MarkdownBlock.semanticMarker)
    let look = session.vaultStyle.look
    let tint = idea ? look.contrasting : session.vaultStyle.effectiveAccent
    let shape = RoundedRectangle(cornerRadius: look.radius * 0.65, style: .continuous)
    HStack(spacing: 9) {
      Button {
        session.openLinkedPage(target.url)
      } label: {
        HStack(spacing: 9) {
          Image(systemName: idea ? look.icon("sparkles") : "link")
            .font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
            .frame(width: 31, height: 31).background(tint.opacity(0.13), in: Circle())
          VStack(alignment: .leading, spacing: 2) {
            Text(idea ? "Same idea" : "See also").font(.caption.weight(.medium)).foregroundStyle(tint)
            Text(target.title).font(.system(size: 14, weight: .semibold, design: look.design)).lineLimit(2)
              .multilineTextAlignment(.leading).foregroundStyle(look.ink)
          }
          Spacer(minLength: 0)
          Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel("Open linked note, " + target.title)
        .help(session.relativePath(target))
      Divider().frame(height: 21)
      Button {
        session.inspectMapLink = target.url
        session.showingMindMap = true
      } label: {
        ViewThatFits(in: .horizontal) {
          Label("Why?", systemImage: look.icon("point.3.connected.trianglepath.dotted")).fixedSize()
          Image(systemName: "point.3.connected.trianglepath.dotted")
        }
      }.buttonStyle(.plain).foregroundStyle(tint)
        .accessibilityLabel("Why is this linked to " + target.title + "?")
        .help("Show the two passages on the mind map")
      Menu {
        Button("Preview note", systemImage: "eye") { session.previewNote = target }
        Button("Edit link", systemImage: "pencil", action: edit)
        Divider()
        Button("Remove link", systemImage: "minus.circle", action: remove)
      } label: { Image(systemName: "ellipsis.circle").font(.body) }
        .fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
        .accessibilityLabel("Link options for " + target.title)
    }.padding(.horizontal, 11).padding(.vertical, 8)
      .background(look.paper.opacity(0.94), in: shape)
      .overlay { shape.fill(tint.opacity(hovered ? 0.12 : 0.055)).allowsHitTesting(false) }
      .overlay { shape.strokeBorder(tint.opacity(hovered ? 0.49 : 0.23)).allowsHitTesting(false) }
      .onHover { hovered = $0 }
      .animation(reduced ? nil : .easeOut(duration: 0.17), value: hovered)
  }
}
