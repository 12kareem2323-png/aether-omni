import SwiftUI

/// Ephemeral. An idle tab retains offsets and a fingerprint, never the body of a note.
struct NoteTabStop {
  let block: Int
  let caret: Int?
  private let digest: Int
  private let code: Bool

  init(_ row: MarkdownBlock, caret: Int? = nil) {
    block = row.id
    self.caret = caret
    digest = Self.fingerprint(row.source)
    code = row.isCode
  }

  private static func fingerprint(_ line: String) -> Int {
    var h = Hasher()
    h.combine(line.utf16.count)
    h.combine(line)
    return h.finalize()
  }

  func locate(in page: PageSnapshot) -> MarkdownBlock? {
    guard let row = page.row(at: block), code == row.isCode, digest == Self.fingerprint(row.source) else { return nil }
    if let caret {
      guard caret >= 0, caret <= row.length else { return nil }
      let view = row.source.utf16
      guard view.index(view.startIndex, offsetBy: caret).samePosition(in: row.source) != nil else { return nil }
    }
    return row
  }
}

/// Keep the top and bottom visible paragraphs independent of the view update
/// cycle. A scroll never needs to publish a new state to the entire window.
@MainActor final class NoteViewport {
  var visible: ClosedRange<Int>?
  var writing: (row: Int, end: Int)?
  var owner: URL?
  var enabled = true

  // Read synchronously, before a mouse-down or a keyboard command replaces
  // the view. Hashing happens only at departure, never for every keystroke.
  func stop(for url: URL, in page: PageSnapshot) -> NoteTabStop? {
    guard owner == url, enabled else { return nil }
    if let writing, visible?.contains(writing.row) != false,
       let row = page.row(at: writing.row) {
      return NoteTabStop(row, caret: writing.end)
    }
    guard let top = visible?.lowerBound, top != page.rows.first?.id,
          let row = page.row(at: top) else { return nil }
    return NoteTabStop(row)
  }

  static func range(_ frames: [Int: CGRect], height: CGFloat) -> ClosedRange<Int>? {
    var low = Int.max, high = Int.min
    for (id, frame) in frames where frame.maxY > 8 && frame.minY < height - 8 {
      low = min(low, id)
      high = max(high, id)
    }
    return low <= high ? low...high : nil
  }
}

extension NotesSession {
  func switchTab(to url: URL) {
    guard url != note && openPages.contains(url) else { return }
    openLinkedPage(url)
    if note == url { resumeTab = url }
  }

  func cycleTab(_ step: Int) {
    guard let note, let index = openPages.firstIndex(of: note), openPages.count > 1 else { return }
    let count = openPages.count
    for i in 1..<count {
      let next = (index + (step < 0 ? -i : i) + count) % count
      let url = openPages[next]
      if indexedNote(url) != nil || FileManager.default.fileExists(atPath: url.path) {
        switchTab(to: url)
        return
      }
    }
  }
}

struct NoteTabStrip: View {
  @ObservedObject var session: NotesSession
  let selected: URL
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Namespace private var tabMotion

  private func title(_ url: URL) -> String {
    session.indexedNote(url)?.title ?? url.deletingPathExtension().lastPathComponent
  }

  private func label(_ page: URL) -> String {
    if let note = session.indexedNote(page) { return session.relativePath(note) }
    return page.lastPathComponent
  }

  var body: some View {
    let look = session.vaultStyle.look
    HStack(spacing: 5) {
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          HStack(spacing: 4) {
            ForEach(session.openPages, id: \.self) { page in
              NoteTabChip(session: session, url: page, title: title(page), path: label(page), active: page == selected)
                .background {
                  if page == selected {
                    look.tile(11).fill(session.vaultStyle.effectiveAccent.opacity(0.17))
                      .overlay { look.tile(11).strokeBorder(session.vaultStyle.effectiveAccent.opacity(0.24)) }
                      .matchedGeometryEffect(id: "current", in: tabMotion)
                  }
                }
                .id(page)
            }
          }
          .padding(.vertical, 3).padding(.horizontal, 5)
          .animation(reduceMotion ? nil : StudioTiming.out(StudioTiming.page), value: session.openPages)
          .animation(reduceMotion ? nil : StudioTiming.spring, value: selected)
        }
        .scrollIndicators(.hidden)
        .onChange(of: selected, initial: true) { _, page in proxy.scrollTo(page, anchor: nil) }
        .background {
          // Recenter once, after the window or inspector settles. Keep the
          // size observation off the rest of the tab strip during live resize.
          GeometryReader { pane in
            Color.clear.task(id: pane.size.width) {
              do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
              guard !Task.isCancelled, session.note == selected else { return }
              proxy.scrollTo(selected, anchor: nil)
            }
          }
          .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      Divider().frame(height: 16)
      Menu {
        ForEach(session.openPages, id: \.self) { page in
          Button {
            session.switchTab(to: page)
          } label: {
            Label(label(page), systemImage: page == selected ? "checkmark" : "doc.text")
          }
        }
        Divider()
        Button("Reopen closed note", systemImage: "arrow.uturn.backward") { session.reopenTab() }
          .disabled(session.closedPages.isEmpty)
        Button("Close other tabs", systemImage: "rectangle.stack.minus") { session.closeOtherTabs() }
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "square.on.square")
          Text("\(session.openPages.count)").monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(session.openPages.count)))
            .animation(reduceMotion ? nil : StudioTiming.out(StudioTiming.count), value: session.openPages.count)
        }.font(.callout.weight(.medium)).padding(.horizontal, 7).frame(height: 26)
          .background(look.accent.opacity(0.09), in: look.tile(9))
      }
      .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
      .accessibilityLabel("Open note tabs").accessibilityValue("\(session.openPages.count) open")
      .help("All open notes · Control-Tab switches notes")
    }
    .padding(.horizontal, 9).padding(.top, 5)
    .background {
      LinearGradient(colors: [look.accent.opacity(0.10), look.contrasting.opacity(0.045)],
                     startPoint: .topLeading, endPoint: .bottomTrailing)
        .background(look.paper).allowsHitTesting(false)
    }
  }
}

private struct NoteTabChip: View {
  @ObservedObject var session: NotesSession
  let url: URL
  let title: String
  let path: String
  let active: Bool
  @State private var hovering = false
  @Environment(\.notebookReduceMotion) private var reduceMotion

  var body: some View {
    let look = session.vaultStyle.look
    let pinned = session.pins.contains(url.path)
    HStack(spacing: 1) {
      Button { session.switchTab(to: url) } label: {
        HStack(spacing: 5) {
          EmblemMark(icon: session.emblems[url], fallback: look.icon("doc.text"), look: look)
            .foregroundStyle(active ? look.accent : Color.secondary)
          Text(title).lineLimit(1).truncationMode(.tail).fontWeight(active ? .semibold : .regular)
            .frame(maxWidth: 148, alignment: .leading)
          if pinned { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.orange) }
        }
        .padding(.leading, 9).padding(.trailing, 3).frame(minHeight: 28).contentShape(Rectangle())
      }
      .buttonStyle(.plain).help(path)
      .accessibilityLabel(title).accessibilityValue(path)
      .accessibilityAddTraits(active ? .isSelected : [])
      Button { session.closePage(url) } label: {
        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
          .frame(width: 21, height: 23).contentShape(Rectangle())
      }
      .buttonStyle(.plain).help("Close this tab").accessibilityLabel("Close " + title)
      .foregroundStyle(active || hovering ? Color.primary : Color.secondary)
    }
    .padding(.trailing, 3)
    .background(look.accent.opacity(hovering && !active ? 0.09 : 0), in: look.tile(11))
    .onHover { hovering = $0 }
    .animation(reduceMotion ? nil : StudioTiming.out(StudioTiming.press), value: hovering)
    .contextMenu {
      if let file = session.indexedNote(url) {
        Button("Preview", systemImage: "eye") { session.previewNote = file }
        Button(pinned ? "Unstar" : "Star", systemImage: pinned ? "star.slash" : "star") { session.togglePin(url) }
      }
      SetHomeButton(session: session, page: url)
      ChangeEmblemButton(session: session, url: url)
      Button("Change cover…", systemImage: "photo") { session.coverTarget = EmblemTarget(id: url, folder: false) }
      Divider()
      Button("Close tab", systemImage: "xmark") { session.closePage(url) }
      Button("Close other tabs", systemImage: "rectangle.stack.minus") {
        if !active { session.switchTab(to: url) }
        if session.note == url { session.closeOtherTabs() }
      }
    }
  }
}
