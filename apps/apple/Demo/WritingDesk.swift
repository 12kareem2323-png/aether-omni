import SwiftUI

struct WritingDesk: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @AppStorage private var typeface: PageTypeface
  @AppStorage private var paper: PagePaper
  @AppStorage private var wide: Bool
  @AppStorage("AetherNotes.showTabs") private var showTabs = true
  @State private var compactTools = false
  @Namespace private var selectionMotion
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var scheme

  init(session: NotesSession, note: URL) {
    self.session = session
    self.note = note
    let prefix = "AetherNotes.page." + note.standardizedFileURL.path
    _typeface = AppStorage(wrappedValue: .vault, prefix + ".typeface")
    _paper = AppStorage(wrappedValue: .automatic, prefix + ".paper")
    _wide = AppStorage(wrappedValue: false, prefix + ".wide")
  }

  var body: some View {
    GeometryReader { available in
      HStack(spacing: 0) {
        writingPage.frame(minWidth: 0, maxWidth: .infinity)
        if session.inspectorOpen && !session.writingFocus && available.size.width >= 610 {
          Divider()
          WritingInspector(session: session, note: note, typeface: $typeface, paper: $paper, wide: $wide)
            .frame(width: min(258, max(212, available.size.width * 0.29)))
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if session.inspectorOpen && !session.writingFocus && available.size.width < 610 {
          HStack {
            Button("Page Tools", systemImage: "slider.horizontal.3") { compactTools.toggle() }
              .popover(isPresented: $compactTools) {
                WritingInspector(session: session, note: note, typeface: $typeface, paper: $paper, wide: $wide)
                  .frame(width: 245, height: min(420, max(250, available.size.height - 80)))
              }
            Spacer()
          }.padding(9).background(.bar)
        }
      }
      .frame(width: available.size.width, height: available.size.height, alignment: .leading)
    }
  }

  private var writingPage: some View {
    let colors = paper.appearance(dark: scheme == .dark, theme: session.vaultStyle.theme)
    return VStack(spacing: 0) {
      if showTabs && session.openPages.count > 1 && !session.writingFocus {
        ScrollViewReader { proxy in
          ScrollView(.horizontal) {
            HStack(spacing: 5) {
              ForEach(session.openPages, id: \.self) { page in
                let title = session.catalog.notes.first(where: { $0.url == page })?.title
                  ?? page.deletingPathExtension().lastPathComponent
                HStack(spacing: 5) {
                  Button { session.openLinkedPage(page) } label: {
                    Label(title, systemImage: "doc.text").lineLimit(1).frame(maxWidth: 170)
                  }.buttonStyle(.plain).help(page.path)
                  Button("Close \(title)", systemImage: "xmark") { session.closePage(page) }
                    .labelStyle(.iconOnly).font(.caption2).buttonStyle(.plain)
                }
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background {
                  if page == note {
                    Capsule().fill(Color.accentColor.opacity(0.14))
                      .matchedGeometryEffect(id: "selectedPage", in: selectionMotion)
                  }
                }
                .id(page)
              }
            }.animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: note)
              .padding(.horizontal, 10).padding(.vertical, 4)
          }.scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(note) }
        }.background { WorkspaceBackdrop(frosted: true) }
      }
      MarkdownPage(session: session, note: note, typeface: typeface.resolved(in: session.vaultStyle.theme), wide: wide)
        .modifier(PageArrival())
        .foregroundStyle(colors.ink)
        .environment(\.colorScheme, paper == .midnight ? .dark : scheme)
        .background { if paper == .automatic, let theme = session.vaultStyle.theme { PaperRuling(preset: theme) } }
        .background(colors.paper)
    }
  }
}
