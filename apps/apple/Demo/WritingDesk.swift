import SwiftUI

struct WritingDesk: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @AppStorage private var typeface: PageTypeface
  @AppStorage private var paper: PagePaper
  @AppStorage private var wide: Bool
  @AppStorage("AetherNotes.showTabs") private var showTabs = true
  @AppStorage("AetherNotes.paperRuling") private var showRuling = true
  @Environment(\.undoManager) private var history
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
      let radius = session.vaultStyle.look.radius
      HStack(spacing: 11) {
        writingPage.frame(minWidth: 0, maxWidth: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: session.writingFocus ? 0 : radius, style: .continuous))
          .overlay {
            if !session.writingFocus {
              RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.primary.opacity(0.09)).allowsHitTesting(false)
            }
          }
        if let tab = session.researchTab, available.size.width >= 640 {
          research(tab).frame(width: min(540, max(320, available.size.width * 0.46)))
            .clipShape(session.vaultStyle.look.tile(18))
            .transition(reduceMotion ? .identity : .move(edge: .trailing).combined(with: .opacity))
        } else if session.inspectorOpen && !session.writingFocus && available.size.width >= 610 {
          WritingInspector(session: session, note: note, typeface: $typeface, paper: $paper, wide: $wide)
            .frame(width: min(310, max(263, available.size.width * 0.31)))
            .transition(reduceMotion ? .identity : .move(edge: .trailing).combined(with: .opacity))
        }
      }
      .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: session.researchTab != nil)
      .overlay { InsertDragPreview(drag: session.insertDrag) }
      .padding(session.writingFocus ? 0 : 11)
      .background { WorkspaceBackdrop().ignoresSafeArea() }
      .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.06), value: session.inspectorOpen)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if session.inspectorOpen && !session.writingFocus && available.size.width < 610 {
          HStack {
            Button("Page Tools", systemImage: "slider.horizontal.3") { compactTools.toggle() }
              .buttonStyle(StudioActionStyle(small: true))
              .popover(isPresented: $compactTools) {
                WritingInspector(session: session, note: note, typeface: $typeface, paper: $paper, wide: $wide)
                  .frame(width: 276, height: min(420, max(250, available.size.height - 80)))
              }
            Spacer()
            Button("Ask tutor", systemImage: session.vaultStyle.look.icon("sparkles")) { session.openTutor() }
              .buttonStyle(StudioActionStyle(small: true))
          }.padding(.horizontal, 12).padding(.bottom, 8)
        }
      }
      .sheet(isPresented: Binding(get: { available.size.width < 640 && session.researchTab != nil }, set: { if !$0 && available.size.width < 640 { session.closeResearch() } })) {
        if let tab = session.researchTab { research(tab).frame(minWidth: 370, minHeight: 310) }
      }
      .frame(width: available.size.width, height: available.size.height, alignment: .leading)
    }
  }

  private func research(_ tab: ResearchTab) -> some View {
    ResearchShelf(tab: tab, close: session.closeResearch,
        notebook: session.semanticSuggestions ? session.semanticNotebook : nil) { markup in
      guard session.note == note else { return }
      session.keepResearch(markup, from: tab, undo: history)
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
                let title = session.indexedNote(page)?.title
                  ?? page.deletingPathExtension().lastPathComponent
                HStack(spacing: 5) {
                  Button { session.openLinkedPage(page) } label: {
                    Label { Text(title) } icon: {
                      EmblemMark(icon: session.emblems[page], fallback: session.vaultStyle.look.icon("doc.text"), look: session.vaultStyle.look)
                    }.lineLimit(1).frame(maxWidth: 170)
                  }.buttonStyle(.plain).help(page.path)
                  Button("Close \(title)", systemImage: "xmark") { session.closePage(page) }
                    .labelStyle(.iconOnly).font(.caption2).buttonStyle(.plain)
                }
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background {
                  if page == note {
                    session.vaultStyle.look.tile(12).fill(session.vaultStyle.effectiveAccent.opacity(0.2))
                      .matchedGeometryEffect(id: "selectedPage", in: selectionMotion)
                  }
                }
                .contextMenu { ChangeEmblemButton(session: session, url: page) }
                .id(page)
              }
            }.animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.15), value: note)
              .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: session.openPages)
              .padding(.horizontal, 10).padding(.vertical, 4)
          }.scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(note) }
        }.padding(.top, 4).background(session.vaultStyle.look.paper)
      }
      MarkdownPage(session: session, note: note, typeface: typeface.resolved(in: session.vaultStyle.theme), wide: wide, ink: colors.ink)
        .modifier(PageArrival())
        .foregroundStyle(colors.ink)
        .environment(\.colorScheme, paper == .midnight ? .dark : scheme)
        .background { if showRuling, paper == .automatic, let theme = session.vaultStyle.theme { PaperRuling(preset: theme) } }
        .background(colors.paper)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: session.vaultStyle.theme)
    }
  }
}
