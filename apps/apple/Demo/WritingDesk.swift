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
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Environment(\.simpleNotebookSurfaces) private var simple
  @Environment(\.colorScheme) private var scheme

  init(session: NotesSession, note: URL) {
    self.session = session
    self.note = note
    let prefix = "AetherNotes.page." + note.standardizedFileURL.path
    _typeface = AppStorage(wrappedValue: .vault, prefix + ".typeface")
    _paper = AppStorage(wrappedValue: .automatic, prefix + ".paper")
    _wide = AppStorage(wrappedValue: false, prefix + ".wide")
  }

  // Only animate the incoming panel. Interpolating the width of the
  // document too forces every visible text view to rewrap every frame.
  private var panelTransition: AnyTransition {
    guard !reduceMotion && !simple else { return .identity }
    return .asymmetric(
      insertion: .opacity.combined(with: .offset(x: 13)).animation(.easeOut(duration: 0.18)),
      removal: .opacity.animation(.easeOut(duration: 0.12)))
  }

  var body: some View {
    // Keep the same document and inspector across fractional width changes.
    let radius = session.vaultStyle.look.radius
    let page = writingPage
    let tools = session.inspectorOpen && !session.writingFocus
      ? WritingInspector(session: session, note: note, typeface: $typeface, paper: $paper, wide: $wide) : nil
    return GeometryReader { available in
      HStack(spacing: 11) {
        page.frame(minWidth: 0, maxWidth: .infinity)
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
            .transition(panelTransition)
        } else if let tools, available.size.width >= 744 {
          tools.frame(width: min(298, max(263, available.size.width - 450)))
            .transition(panelTransition)
        }
      }
      .overlay { InsertDragPreview(drag: session.insertDrag) }
      .padding(session.writingFocus ? 0 : 11)
      .background { WorkspaceBackdrop(windowPane: true).ignoresSafeArea(.container, edges: .vertical) }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let tools, available.size.width < 744 {
          HStack {
            Button("Page Tools", systemImage: "slider.horizontal.3") { compactTools.toggle() }
              .buttonStyle(StudioActionStyle(small: true))
              .popover(isPresented: $compactTools) {
                tools.frame(width: 276, height: min(420, max(250, available.size.height - 80)))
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
        NoteTabStrip(session: session, selected: note)
      }
      MarkdownPage(session: session, note: note, typeface: typeface.resolved(in: session.vaultStyle),
                   wide: wide, ink: colors.ink, paper: colors.paper)
        .modifier(PageArrival())
        .foregroundStyle(colors.ink)
        .environment(\.colorScheme, paper == .midnight ? .dark : scheme)
        .background { if showRuling, paper == .automatic, let theme = session.vaultStyle.theme { PaperRuling(preset: theme) } }
        .background(colors.paper)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: session.vaultStyle.theme)
    }
  }
}
