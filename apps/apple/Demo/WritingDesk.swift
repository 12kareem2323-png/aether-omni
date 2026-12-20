import SwiftUI

/// Read the parent's proposal directly. Feeding measured widths back into
/// the root view through @State can make the inspector change its own
/// available width while the document is reflowing.
struct DeskPanels: Equatable {
  let dockTools: Bool
  let browserWidth: CGFloat?
  let popoverHeight: CGFloat

  init(_ size: CGSize, tools: Bool, browsing: Bool) {
    let width = size.width
    dockTools = width >= 744
    let requested: CGFloat = browsing ? (width * 0.46 / 8).rounded() * 8 : 320
    browserWidth = width >= 640 ? min(540, max(320, requested)) : nil
    popoverHeight = tools && !dockTools ? min(420, max(250, size.height - 80)) : 420
  }
}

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
    let usingTools = tools != nil
    let browsing = session.researchTab != nil
    return GeometryReader { available in
      let panels = DeskPanels(available.size, tools: usingTools, browsing: browsing)
      HStack(spacing: 11) {
        page.frame(minWidth: 0, maxWidth: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: session.writingFocus ? 0 : radius, style: .continuous))
          .overlay {
            if !session.writingFocus {
              RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.primary.opacity(0.09)).allowsHitTesting(false)
            }
          }
        if let tab = session.researchTab, let width = panels.browserWidth {
          research(tab).frame(width: width)
            .clipShape(session.vaultStyle.look.tile(18))
            .transition(panelTransition)
        } else if let tools, panels.dockTools {
          tools.frame(width: 298)
            .transition(panelTransition)
        }
      }
      .overlay { InsertDragPreview(drag: session.insertDrag) }
      .padding(session.writingFocus ? 0 : 11)
      .background { WorkspaceBackdrop(windowPane: true).ignoresSafeArea(.container, edges: .vertical) }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let tools, !panels.dockTools {
          HStack {
            Button("Page Tools", systemImage: "slider.horizontal.3") { compactTools.toggle() }
              .buttonStyle(StudioActionStyle(small: true))
              .popover(isPresented: $compactTools) {
                tools.frame(width: 276, height: panels.popoverHeight)
              }
            Spacer()
            Button("Ask tutor", systemImage: session.vaultStyle.look.icon("sparkles")) { session.openTutor() }
              .buttonStyle(StudioActionStyle(small: true))
          }.padding(.horizontal, 12).padding(.bottom, 8)
        }
      }
      .sheet(isPresented: Binding(
        get: { panels.browserWidth == nil && session.researchTab != nil },
        set: { if !$0 && panels.browserWidth == nil { session.closeResearch() } }
      )) {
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
      // Size the text from the page slot, outside the scroll view. During an
      // inspector transition, containerRelativeFrame inside a lazy stack can
      // cycle through intermediate measurements and repeatedly refit drawings.
      GeometryReader { slot in
        let width = ReadingMeasure.column(available: slot.size.width,
                                          maximum: wide ? nil : session.vaultStyle.measure.points)
        MarkdownPage(session: session, note: note, typeface: typeface.resolved(in: session.vaultStyle),
                     columnWidth: width, ink: colors.ink, paper: colors.paper)
      }
        .modifier(PageArrival())
        .foregroundStyle(colors.ink)
        .environment(\.colorScheme, paper == .midnight ? .dark : scheme)
        .background { if showRuling, paper == .automatic, let theme = session.vaultStyle.theme { PaperRuling(preset: theme) } }
        .background(colors.paper)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: session.vaultStyle.theme)
    }
  }
}
