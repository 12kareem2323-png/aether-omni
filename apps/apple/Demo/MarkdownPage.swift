import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Moving across the page should only invalidate the two affected rows.
private struct ReadingLine<Content: View>: View {
  let edit: () -> Void
  @ViewBuilder var content: Content
  @State private var hovered = false

  var body: some View {
    HStack(alignment: .top, spacing: 7) {
      Button(action: edit) {
        Image(systemName: "pencil").font(.caption2).frame(width: 14, height: 19)
      }
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .help("Edit block")
      .accessibilityLabel("Edit block")
      .opacity(hovered ? 1 : 0)
      content
    }
    .onHover { hovered = $0 }
  }
}

/// Keep the visual centre continuous while changing line widths in small,
/// predictable steps. A 1 pt resize can otherwise remeasure every visible
/// paragraph and refit an embedded canvas for no visible change in wrapping.
enum ReadingMeasure {
  static func column(available: CGFloat, maximum: CGFloat?) -> CGFloat {
    guard available.isFinite else { return maximum ?? 0 }
    let inner = max(0, available - 68)
    guard inner >= 200 else { return inner }
    if let maximum, inner >= maximum { return maximum }
    // 26–42 pt margins keep the block handles outside the text.
    let snapped = (inner / 16).rounded(.toNearestOrAwayFromZero) * 16
    return min(maximum ?? snapped, snapped)
  }
}

struct MarkdownPage: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let typeface: PageTypeface
  let columnWidth: CGFloat
  @State private var active: Int?
  @State private var viewport = NoteViewport()
  @State private var presentation = PagePresentationCache()
  @AppStorage("AetherNotes.resumeTabs") private var resumeTabs = true
  @State private var draft = ""
  @State private var activeCode = false
  private var line: WritingLine { WritingLine(draft, code: activeCode) }
  private var visibleDraft: String { line.content(of: draft) }
  @State private var namingTitle: Int?
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var canvasScheme
  @State private var caret = ParagraphCaret()
  @State private var selection = NSRange(location: 0, length: 0)
  @State private var isComposing = false
  @State private var focusedBlock: Int?
  @State private var pendingPrediction = false
  @ObservedObject private var voice = QuickDictation.shared
  @AppStorage("AetherNotes.autoFinishDictation") private var autoFinish = true
  @AppStorage("AetherNotes.spelling") private var spelling = true
  @AppStorage("AetherNotes.autocorrect") private var autocorrect = true
  @Environment(\.undoManager) private var undo
  let ink: Color
  let paper: Color
  @State private var suggestion = 0
  @State private var hideSuggestions = false
  @AppStorage("AetherNotes.writingSuggestions") private var writingSuggestions = true
  @AppStorage("AetherNotes.personaliseWriting") private var personalised = true
  private struct WordRequest: Equatable {
    let note: URL
    let block: Int
    let paragraph: String
    let personalised: Bool
  }
  @State private var wordRequest: WordRequest?
  @State private var words: WritingSuggestion?
  @State private var highlightedBlock: Int?
  @State private var findRequest: UUID?
  @State private var findQuery = ""
  @State private var found: NoteFindQuery.Match?
  @State private var recap: RecapResult?
  @State private var showBacklinks = false
  @State private var linkPhrase: LinkPhrase?
  private struct InsertRequest: Identifiable {
    let id = UUID()
    let anchor: BlockDestination
    let revision: UInt64
    let kind: BlockKind
  }
  @State private var deferredInsert: InsertRequest?
  @State private var acceptedInsert: (String, InsertRequest)?
  @State private var inserted: Int?
  @State private var blockMotion: BlockDragAppearance = .idle

  var body: some View {
    let page = session.pageSnapshot
    let blocks = page.rows, headings = page.headings, queries = page.queries, firstEmpty = page.firstEmpty
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: session.vaultStyle.spacing.points) {
          if !session.writingFocus, let picture = session.covers.art(for: note) {
            Button { session.coverTarget = EmblemTarget(id: note, folder: false) } label: {
              CoverBand(picture: picture)
                .frame(height: 126).clipShape(session.vaultStyle.look.tile(16))
                .overlay { session.vaultStyle.look.tile(16).strokeBorder(ink.opacity(0.09)) }
                .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 8)
              .accessibilityLabel("Change cover, \(picture.title)").help("Change or remove the cover")
          }
          // A lazy stack must see exactly one child for each element. Using the
          // character offset as its identity recreated the rest of the document
          // after every keypress. Keep offsets for edits, row numbers for layout.
          ForEach(blocks.indices, id: \.self) { index in
            let block = blocks[index]
            VStack(alignment: .leading, spacing: session.vaultStyle.spacing.points) {
              if let query = queries[block.id] {
                VaultQueryResults(session: session, query: query).id(query)
              }
              blockRow(block, showPrompt: block.id == firstEmpty)
              .background {
                if highlightedBlock == block.id || found?.block == block.id {
                  RoundedRectangle(cornerRadius: 8).fill(session.vaultStyle.effectiveAccent.opacity(0.2)).padding(-4)
                    .transition(.opacity).allowsHitTesting(false)
                }
              }
              .background {
                if inserted == block.id {
                  RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(session.vaultStyle.effectiveAccent.opacity(0.14)).padding(-3)
                    .transition(.opacity).allowsHitTesting(false)
                }
              }
              .modifier(BlockDragRow(offset: block.id, appearance: $blockMotion))
              .anchorPreference(key: NoteRowAnchors.self, value: .bounds) { [block.id: $0] }
            }
          }
          Button { continueWriting() } label: {
            HStack(spacing: 7) {
              Image(systemName: "text.cursor")
              Text("Continue writing")
            }.font(.callout).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
              .padding(.leading, 21).contentShape(Rectangle())
          }.buttonStyle(.plain).help("Place the cursor at the end of the note")
          ClassBriefCard(session: session, note: note)
          NoteRecapCard(session: session, note: note, result: recap).id("note-recap")
          DisclosureGroup("Backlinks", isExpanded: $showBacklinks) {
            if showBacklinks { backlinks }
          }
          .font(.subheadline.weight(.medium))
          .padding(.top, 24)
        }
        .frame(width: columnWidth, alignment: .leading)
        .padding(.vertical, 34)
        .frame(maxWidth: .infinity)
      }
      .modifier(InlineBlockMoves(session: session, note: note, appearance: $blockMotion, viewport: viewport) { kind, offset in
        insert(kind, droppingAt: offset)
      })
      .safeAreaInset(edge: .top, spacing: 0) {
        Group {
          if let ticket = findRequest {
            NoteFindStrip(session: session, query: $findQuery, request: ticket, hit: $found,
                          select: selectMatch, close: closeFind)
              .transition(reduceMotion ? .identity : .opacity)
          } else {
            writingBar(headings: headings, scroll: scroll)
          }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .notebookBar(radius: 15)
        .padding(.horizontal, 10).padding(.vertical, 5)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: 0) {
          if writingSuggestions, let active, active != namingTitle, !activeCode,
             !voice.busy, findRequest == nil {
            suggestionBar
          }
          DictationBar(voice: voice, insert: insertSpeech)
        }
        .background(paper)
      }
      .onChange(of: voice.state) { _, state in
        if state == .review && voice.target == dictationTarget && !isComposing { insertSpeech() }
      }
      .font(.system(size: 16, design: typeface.design))
      .defaultScrollAnchor(.top)
      .onReceive(session.pageCommands) { command in
        guard session.note == note, !isComposing else { return }
        handle(command)
      }
      .task(id: inserted) {
        guard let inserted else { return }
        do { try await Task.sleep(for: .milliseconds(370)) } catch { return }
        if self.inserted == inserted {
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { self.inserted = nil }
        }
      }
      // Wait until AppKit restores the parent window before creating a new
      // first responder. The dismissing sheet otherwise steals the caret.
      .sheet(item: $linkPhrase) { request in
        PhraseLinkPicker(session: session, note: note, request: request) { target in
          guard session.note == note, active == request.offset, !activeCode, !isComposing,
                let index = session.wikiIndex, let current = session.indexedNote(target.url) else { return false }
          guard let edit = request.linking(to: current, from: note, in: index, current: draft,
                                           revision: session.textRevision) else { return false }
          updateDraft(edit.source, action: "Link Selected Words")
          guard draft.utf8.elementsEqual(edit.source.utf8) else { return false }
          setCaret(edit.selection)
          return true
        }
      }
      .sheet(item: $deferredInsert, onDismiss: finishInsert) { request in
        if request.kind == .illustration || request.kind == .diagram {
          StudyVisualSheet(session: session, note: note,
            kind: request.kind == .diagram ? .diagram : .illustration) { acceptedInsert = ($0, request) }
        } else {
          StudyInsert(kind: request.kind) { acceptedInsert = ($0, request) }
        }
      }
      .onAppear {
        session.pageEdits.connect(undo)
        viewport.owner = note
        session.activeViewport = viewport
        viewport.enabled = resumeTabs
        let resume = session.resumeTab == note
        if resume { session.resumeTab = nil }
        if session.firstClassNote == note,
          let header = blocks.firstIndex(where: { $0.source == "## Key ideas" }),
          let body = blocks.dropFirst(header + 1).first(where: { $0.source.isEmpty }) {
          session.firstClassNote = nil
          edit(body)
        } else if session.firstTypingNote == note, let title = blocks.first {
          session.firstTypingNote = nil
          namingTitle = title.id
          draft = title.source
          active = title.id
        } else if resume && resumeTabs, session.anchor == nil, session.searchReveal == nil,
                  let stop = session.tabStops[note], let row = stop.locate(in: page) {
          if let caret = stop.caret {
            edit(row, selected: NSRange(location: caret, length: 0))
            hideSuggestions = true
          }
          reveal(row.id, in: scroll, anchor: stop.caret == nil ? .top : .center)
        }
      }
      .onChange(of: resumeTabs) { _, enable in viewport.enabled = enable }
      .onChange(of: isComposing) { _, _ in captureSelection() }
      .onChange(of: findRequest) { _, _ in captureSelection() }
      .onDisappear {
        if session.note == note {
          session.hasActiveParagraph = false
          session.activeEmphasis = []
        }
      }
      .onChange(of: selection) { _, _ in refreshEmphasis() }
      .onChange(of: session.textRevision) { _, _ in refreshEmphasis() }
      .environment(\.openURL, OpenURLAction { url in open(url) })
      .background { RecapPreparation(session: session, note: note, output: $recap) }
      .task(id: session.recapRequest) {
        guard session.recapRequest != nil else { return }
        active = nil
        await Task.yield()
        if !Task.isCancelled {
          withAnimation(reduceMotion ? nil : .smooth(duration: 0.27)) {
            scroll.scrollTo("note-recap", anchor: .center)
          }
        }
      }
      .task(id: session.searchReveal?.id) {
        guard let result = session.searchReveal, result.note == note,
              let target = blocks.last(where: { $0.id <= result.offset }) else { return }
        active = nil
        await Task.yield()
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
          reveal(target.id, in: scroll, anchor: .center)
          highlightedBlock = target.id
        }
        do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
        guard session.searchReveal?.id == result.id else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) { highlightedBlock = nil }
        session.searchReveal = nil
      }
      .onChange(of: found) { _, hit in
        guard let hit, hit.revision == session.textRevision else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.18)) {
          reveal(hit.block, in: scroll, anchor: .center)
        }
      }
      .onChange(of: session.anchor, initial: true) { _, anchor in
        guard let anchor else { return }
        if let block = blocks.first(where: {
          $0.anchor?.localizedCaseInsensitiveCompare(anchor) == .orderedSame
        }) {
          reveal(block.id, in: scroll, anchor: .top)
        }
        session.anchor = nil
      }
      .onChange(of: session.arrangementRevision) { _, _ in
        if let position = session.pageEdits.restoredCaret,
           let target = blocks.last(where: { $0.id <= position }) {
          edit(target, selected: NSRange(location: min(target.length, position - target.id), length: 0))
          hideSuggestions = true
          return
        }
        active = nil
        selection = NSRange(location: 0, length: 0)
        draft = ""
      }
      .onChange(of: active) { _, id in
        guard session.note == note else { return }
        if namingTitle != id { namingTitle = nil }
        session.editingLineOffset = id
        session.hasActiveParagraph = id != nil
        refreshEmphasis()
        if let id { reveal(id, in: scroll, anchor: nil) }
        else { focusedBlock = nil }
        isComposing = false
      }
    }
  }

  private func writingBar(headings: [MarkdownBlock], scroll: ScrollViewProxy) -> some View {
    HStack {
      let selecting = active != nil && selection.length > 0 && !isComposing && !activeCode && !voice.busy
      if selecting {
        FormatActions(compact: true, active: session.activeEmphasis) { handle(.inline($0)) }
          .transition(reduceMotion ? .identity : .opacity)
      } else {
        ViewThatFits(in: .horizontal) {
          pageHeader
          pageIcon
        }
        writingControls
      }
      if selecting {
        Button {
          if let active {
            linkPhrase = LinkPhrase(source: draft, selection: selectedRange, offset: active,
                                    revision: session.textRevision)
            if linkPhrase == nil {
              session.error = "Select plain words outside links or code and try again."
            }
          }
        } label: {
          Image(systemName: "link").frame(width: 25, height: 21).contentShape(Rectangle())
        }.buttonStyle(InsertTileStyle())
          .keyboardShortcut("l", modifiers: .command)
          .accessibilityLabel("Link selected words").help("Keep these words and link to another note (⌘L)")
        Button {
          if let request = TutorRequest.selection(selection, in: visibleDraft) { session.tutorRequest = request }
        } label: {
          ViewThatFits(in: .horizontal) {
            Label("Explain", systemImage: session.vaultStyle.look.icon("sparkles")).fixedSize()
            Image(systemName: session.vaultStyle.look.icon("sparkles"))
          }
        }.buttonStyle(StudioActionStyle(prominent: true, small: true))
          .accessibilityLabel("Explain selection").help("Explain only the selected words on this Mac (⇧⌘J)")
          .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
      }
      Spacer(minLength: 8)
      if selecting {
        Button("Clear selection", systemImage: "xmark.circle.fill") {
          setCaret(NSRange(location: NSMaxRange(selectedRange), length: 0))
        }.buttonStyle(.plain).foregroundStyle(.secondary).labelStyle(.iconOnly).help("Clear selection")
      } else if !headings.isEmpty {
        Menu {
          ForEach(headings.indices, id: \.self) { index in
            let heading = headings[index]
            Button(
              String(
                heading.source.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))
            ) {
              let latest = session.pageSnapshot.headings
              guard session.note == note, latest.indices.contains(index),
                    latest[index].source.utf8.elementsEqual(heading.source.utf8) else { return }
              withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                reveal(latest[index].id, in: scroll, anchor: .top)
              }
            }
          }
        } label: { Label("Outline", systemImage: "list.bullet.indent").labelStyle(.iconOnly) }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Outline").help("Jump to a heading")
      }
      if !selecting {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 5) { DocumentStatus(session: session, note: note) }
          SaveIndicator(session: session, note: note, compact: true)
        }
        if active != nil {
          finishButton
        }
      }
    }
    .animation(reduceMotion ? nil : .spring(duration: 0.19, bounce: 0.1), value: selection.length > 0)
  }

  /// This control occupies the same space before and after a match arrives.
  /// Keeping a fixed height avoids changing the scroll inset around the caret.
  private var finishButton: some View {
    let waiting = session.waitingConnectionTitles
    let help = waiting.isEmpty
      ? "Finish writing (⌘Return). Related notes link automatically after you finish."
      : "Finish writing to link " + waiting.joined(separator: ", ") + " (⌘Return)"
    return Button(action: finishWriting) {
      HStack(spacing: 4) {
        Image(systemName: waiting.isEmpty ? "checkmark" : "link")
          .frame(width: 15, height: 15)
          .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        Text("Done")
      }
      .fixedSize()
    }
    .buttonStyle(StudioActionStyle(prominent: !waiting.isEmpty, small: true))
    .disabled(isComposing || voice.busy)
    .accessibilityLabel("Done writing")
    .accessibilityHint(Text(help))
    .help(help)
  }

  private func finishWriting() {
    guard session.note == note, active != nil, !isComposing, !voice.busy, session.save() else { return }
    namingTitle = nil
    hideSuggestions = true
    active = nil
  }

  private func closeFind() {
    findRequest = nil
    found = nil
  }

  private func selectMatch(_ hit: NoteFindQuery.Match) {
    guard session.note == note, !isComposing,
          let target = hit.inPage(session.pageSnapshot, revision: session.textRevision),
          !target.isCode, target.generatedReference == nil, !target.source.hasPrefix("!["),
          hit.range.location >= WritingLine(target.source).prefix.utf16.count else { return }
    closeFind()
    edit(target, selected: hit.range)
    hideSuggestions = true
  }

  // Only a collapsed insertion point may be restored. Typing on return
  // cannot overwrite text that happened to be selected in the old tab.
  private func captureSelection() {
    guard session.note == note else { return }
    if let active, !isComposing, findRequest == nil, selection.location != NSNotFound,
       NSMaxRange(selection) <= visibleDraft.utf16.count {
      viewport.writing = (active, NSMaxRange(line.sourceRange(selection)))
    } else {
      viewport.writing = nil
    }
  }

  private func refreshEmphasis() {
    captureSelection()
    guard session.note == note else { return }
    var result: Set<InlineStyle> = []
    if active != nil, !activeCode, !isComposing, selection.length > 0 || draft.utf16.count <= 2048 {
      result = FormattingSpan(draft, selection: line.sourceRange(selection))?.active ?? []
    }
    if session.activeEmphasis != result { session.activeEmphasis = result }
  }

  private var pageHeader: some View {
    HStack(spacing: 7) {
      pageIcon
      Text(verbatim: note.deletingLastPathComponent().lastPathComponent)
        .font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(.secondary)
    }
  }

  private var pageIcon: some View {
    Button { session.emblemTarget = EmblemTarget(id: note, folder: false) } label: {
      EmblemMark(icon: session.emblems[note], fallback: session.vaultStyle.look.icon("doc.text"), look: session.vaultStyle.look)
        .font(.system(size: session.emblems[note] == nil ? 13 : 18, weight: .medium))
        .foregroundStyle(session.vaultStyle.effectiveAccent).frame(width: 27, height: 26)
        .background(session.vaultStyle.effectiveAccent.opacity(0.11), in: session.vaultStyle.look.tile(9))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).help("Choose an emoji or symbol").accessibilityLabel("Change note icon")
  }

  private var writingControls: some View {
    HStack(spacing: 6) {
      Menu {
        ForEach(ParagraphStyle.allCases, id: \.self) { style in
          Button(style.rawValue, systemImage: style.symbol) { applyStyle(style) }
        }
        Divider()
        ForEach(InlineStyle.allCases, id: \.self) { style in
          Button(style.rawValue, systemImage: style.symbol) { handle(.inline(style)) }
        }.disabled(active == nil || activeCode)
        Divider()
        Button("Find in This Note…", systemImage: "magnifyingglass") { handle(.findHere) }
        EditCoverButton(session: session, note: note)
        Toggle("Writing suggestions", isOn: $writingSuggestions)
        Toggle("Check spelling", isOn: $spelling)
        Toggle("Correct spelling automatically", isOn: $autocorrect).disabled(!spelling)
        Button("Check spelling now") {
          if let view = NSApp.keyWindow?.firstResponder as? BlockTextView { view.checkSpelling(nil) }
        }.disabled(active == nil || activeCode)
        Divider()
        Toggle("Finish dictation after a pause", isOn: $autoFinish)
        Button("Dictate from an audio file…", systemImage: "waveform") {
          let destination = dictationTarget
          let picker = NSOpenPanel()
          picker.title = "Dictate up to two minutes of speech"
          picker.allowedContentTypes = [.audio]
          picker.allowsMultipleSelection = false
          guard picker.runModal() == .OK, let file = picker.url else { return }
          voice.fromFile(file, at: destination)
        }.disabled(voice.busy || voice.state == .review)
      } label: { Label("Text style", systemImage: "textformat").labelStyle(.iconOnly) }
      .accessibilityLabel("Text style").help("Choose a paragraph or text style")
      Button {
        applyStyle(.task)
      } label: { Image(systemName: "checklist") }
        .accessibilityLabel("Checklist").help("Start a checklist or change the active paragraph")
      Button {
        if voice.state == .listening { voice.finish() }
        else { voice.start(at: dictationTarget, autoFinish: autoFinish) }
      } label: {
        Image(systemName: voice.state == .listening ? "stop.circle.fill" : "mic")
          .foregroundStyle(voice.state == .listening ? Color.red : session.vaultStyle.effectiveAccent)
      }
      .keyboardShortcut("d", modifiers: [.command, .shift])
      .disabled(isComposing || [.review, .requesting, .transcribing].contains(voice.state))
      .accessibilityLabel(voice.state == .listening ? "Finish dictation" : "Dictate")
      .help(voice.state == .listening ? "Finish and insert speech (⇧⌘D)" : "Dictate into this note, offline in English (⇧⌘D)")
      addMenu
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).buttonStyle(.borderless)
      .fixedSize().foregroundStyle(session.vaultStyle.effectiveAccent)
  }

  private var dictationTarget: DictationTarget {
    .init(note: note, block: active, draft: draft, range: selectedRange, revision: session.textRevision)
  }

  private func insertSpeech() {
    guard session.note == note, !isComposing, voice.state == .review, !voice.transcript.isEmpty else { return }
    let location = dictationTarget
    if let id = active {
      guard let (value, position) = location.inserting(voice.transcript),
            let block = session.pageSnapshot.rows.first(where: { $0.id == id }),
            block.source.utf8.elementsEqual(draft.utf8) else { return }
      updateDraft(value, action: "Insert Dictation")
      setCaret(position)
    } else {
      put(voice.transcript, editAfter: true)
    }
    voice.cancel()
  }

  private func continueWriting() {
    guard !isComposing, let row = session.continueParagraph(in: note, undo: undo) else { return }
    namingTitle = nil
    edit(row)
  }

  private func applyStyle(_ style: ParagraphStyle) {
    guard !isComposing, active == nil || !activeCode else { return }
    namingTitle = nil
    handle(.format(style))
  }

  private func reveal(_ offset: Int, in scroll: ScrollViewProxy, anchor: UnitPoint?) {
    let page = session.pageSnapshot
    guard let index = page.index(at: offset) else { return }
    // Animating a cross-document jump can force layout of hundreds of
    // intermediate blocks. Keep short hops animated, and land directly on
    // distant search matches, restored tab positions and outline entries.
    if let range = viewport.visible,
       let top = page.index(at: range.lowerBound), let bottom = page.index(at: range.upperBound),
       ((top - 32)...(bottom + 32)).contains(index) {
      scroll.scrollTo(index, anchor: anchor)
    } else {
      var jump = Transaction(animation: nil)
      jump.disablesAnimations = true
      withTransaction(jump) { scroll.scrollTo(index, anchor: anchor) }
    }
  }

  @ViewBuilder private func blockRow(_ block: MarkdownBlock, showPrompt: Bool) -> some View {
    if active == block.id {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .top, spacing: 6) {
          markerView(line, source: draft) { replacement in
            let caret = selectedRange
            updateDraft(replacement)
            setCaret(caret)
          }
          editor(for: block)
        }.padding(.leading, 21 + line.margin).padding(.vertical, 2)
        if showsSlash {
          slashPalette
        } else if let completion, !block.isCode {
          PageFinder(
            session: session, query: completion.query, compact: true, selected: $suggestion
          ) { page in
            insertLink(page)
          }
          .padding(6)
          .workspaceGlass(radius: 11)
          .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -3)))
        }
      }
      .task(id: pendingWords) { await suggestWords(pendingWords) }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: completion != nil)
    } else if !block.isCode, let vault = session.vault,
      let board = VelinBoardLink.resolve(block.source, in: vault, beside: note) {
      VelinBoardEmbed(url: board).id(board)
    } else if let page = session.pageForReference(block, from: note) {
      ReferenceRow(session: session, note: note, target: page, block: block) {
        active = nil
        draft = ""
        session.removeGeneratedLink(block, from: note, to: page.url, undo: undo)
      } edit: { edit(block) }
      .padding(.leading, 21)
    } else if block.source.isEmpty {
      Button {
        edit(block)
      } label: {
        if showPrompt {
          Text("Start writing, or type / for blocks")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          Color.clear.frame(maxWidth: .infinity).frame(height: 5).contentShape(Rectangle())
        }
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Edit blank line")
    } else {
      let item = presentation.marker(for: block.source, code: block.isCode)
      ReadingLine(edit: { edit(block) }) {
        if block.isCode || RecallBlock(block.source) != nil || block.source.contains("](") || block.source.contains("[[")
          || item.isTask {
          display(block, item: item).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          display(block, item: item)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { edit(block, mouse: NSEvent.mouseLocation) }
        }
      }
      .padding(.leading, block.isCode ? 0 : item.margin)
    }
  }

  private func editor(for block: MarkdownBlock) -> some View {
    let title = namingTitle == block.id
    let hint = title ? "Title" : (line.isTask ? "Checklist item" : "Write a note, or type /")
    let writing = !block.isCode && !showsSlash && !draft.contains("[[") && !draft.contains("\u{60}") &&
      !draft.contains("](") && !draft.contains("://") && !draft.contains("@")
    let ghost = preview.flatMap { $0.removing.isEmpty ? $0.insertion : nil } ?? ""
    return NativeParagraph(text: visibleDraft, font: editorFont, color: NSColor(ink), placeholder: hint,
      label: title ? "Page title" : "Edit block", caret: caret, suffix: ghost,
      spelling: spelling && writing, autocorrect: spelling && autocorrect && writing,
      history: session.pageEdits, edit: { value, range, correcting in
        guard active == block.id, session.note == note else { return }
        let prefix = line.prefix
        if value.contains(where: \.isNewline) {
          // Paste, dictation services and Shift-Return may insert several lines
          // into a single native view. Follow the caret into the new Markdown row.
          let updated = prefix + value
          let location = block.id + prefix.utf16.count + min(value.utf16.count, range.location)
          updateDraft(updated, action: "Insert Text")
          if let target = session.pageSnapshot.rows.last(where: { $0.id <= location }) {
            namingTitle = nil
            edit(target, selected: NSRange(location: min(target.length, location - target.id), length: 0))
          }
          return
        }
        updateDraft(prefix + value, action: correcting ? "Correct Spelling" : "Typing")
        if line.prefix != prefix {
          setCaret(NSRange(location: prefix.utf16.count + range.location, length: range.length))
        } else { selection = range }
      }, selection: { range, composing in
        guard active == block.id else { return }
        if range.location != NSNotFound && NSMaxRange(range) <= visibleDraft.utf16.count { selection = range }
        isComposing = composing
      }, focus: { value in
        guard active == block.id else { return }
        focusedBlock = value ? block.id : nil
      }, command: { key, range in
        guard active == block.id, session.note == note else { return false }
        selection = range
        return perform(key, in: block)
      })
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var editorFont: NSFont {
    if activeCode { return .monospacedSystemFont(ofSize: 14, weight: .regular) }
    let size: CGFloat
    let weight: NSFont.Weight
    switch line.marker {
    case .heading(1): (size, weight) = (34, .bold)
    case .heading(2): (size, weight) = (21, .semibold)
    case .heading: (size, weight) = (17, .semibold)
    default: (size, weight) = (16, .regular)
    }
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    let design: NSFontDescriptor.SystemDesign = switch typeface {
    case .serif: .serif
    case .round: .rounded
    case .mono: .monospaced
    default: .default
    }
    return base.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? base
  }

  private func perform(_ key: ParagraphKey, in block: MarkdownBlock) -> Bool {
    switch key {
    case .finishWriting:
      finishWriting()
    case .explain:
      guard !isComposing, let request = TutorRequest.selection(selection, in: visibleDraft) else { return false }
      session.tutorRequest = request
    case .escape:
      if completion != nil || showsSlash || preview != nil || pendingPrediction { hideSuggestions = true }
      else { active = nil }
    case .accept:
      if let preview { accept(preview) }
      else if completion != nil { session.pickPage.send(.link) }
      else if showsSlash, let kind = selectedSlash { insert(kind, replacingSlash: true) }
      else { return false }
    case .enter:
      if ["/date", "/today"].contains(draft.lowercased()), let preview { accept(preview) }
      else if completion != nil && !block.isCode { session.pickPage.send(.link) }
      else if showsSlash, let kind = selectedSlash { insert(kind, replacingSlash: true) }
      else {
        namingTitle = nil
        splitParagraph(block, at: selectedRange)
      }
    case .up, .down:
      if !block.isCode && (completion != nil || showsSlash) { suggestion += key == .down ? 1 : -1 }
      else if selection.length == 0,
              let view = NSApp.keyWindow?.firstResponder as? BlockTextView,
              view.string == visibleDraft {
        let target = key == .down ? visibleDraft.utf16.count : 0
        let cursor = view.firstRect(forCharacterRange: selection, actualRange: nil)
        let boundary = view.firstRect(forCharacterRange: NSRange(location: target, length: 0), actualRange: nil)
        guard abs(cursor.midY - boundary.midY) < 1 else { return false }
        return moveCaret(from: block, forward: key == .down)
      } else { return false }
    case .previous, .next:
      return moveCaret(from: block, forward: key == .next)
    case .backspace:
      if !line.prefix.isEmpty {
        namingTitle = nil
        updateDraft(visibleDraft)
        setCaret(NSRange(location: 0, length: 0))
      } else { return joinParagraph(block, forward: false) }
    case .delete: return joinParagraph(block, forward: true)
    case .undoStructure: return session.undoStructure(redo: false)
    case .redoStructure: return session.undoStructure(redo: true)
    case .bold: handle(.inline(.bold))
    case .italic: handle(.inline(.italic))
    }
    return true
  }

  private func joinParagraph(_ block: MarkdownBlock, forward: Bool) -> Bool {
    let page = session.pageSnapshot
    guard let i = page.index(at: block.id),
          let change = WritingLine.join(page.rows, at: i, forward: forward, in: session.text) else { return false }
    let removed = (session.text as NSString).substring(with: change.cut)
    let edit = PageEdits.Edit(before: removed, after: "", offset: change.cut.location)
    guard session.applyArrangement(note: note, expected: session.text, replacement: change.text,
                                   undo: undo, actionName: "Join Paragraphs", edit: edit) else { return false }
    let revision = session.arrangementRevision
    Task { @MainActor in
      await Task.yield()
      guard session.note == note, session.arrangementRevision == revision, session.text.utf8.elementsEqual(change.text.utf8),
            let new = session.pageSnapshot.row(at: change.start) else { return }
      self.edit(new, selected: NSRange(location: change.offset, length: 0))
    }
    return true
  }

  private func suggestionLabel(_ value: WritingSuggestion) -> String {
    if !value.source.hasSuffix(" "), !value.insertion.hasPrefix(" "), value.removing.isEmpty,
       let suffix = value.source.suffix(120).split(whereSeparator: \.isWhitespace).last, suffix.allSatisfy(\.isLetter) {
      return String(suffix) + value.insertion
    }
    return value.insertion.trimmingCharacters(in: .whitespaces)
  }

  /// Keep the acceptance target outside the scroll view. Late predictions
  /// must not push the next paragraph away from the pointer or caret.
  private var suggestionBar: some View {
    HStack(spacing: 8) {
      if let preview {
        Button { accept(preview) } label: {
          HStack(spacing: 7) {
            Image(systemName: "text.cursor")
            Text(suggestionLabel(preview)).fontWeight(.medium).lineLimit(1)
            Text("Tab").font(.caption2.monospaced()).padding(.horizontal, 5).padding(.vertical, 1)
              .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
          }
          .padding(.horizontal, 9).padding(.vertical, 3)
          .background(session.vaultStyle.effectiveAccent.opacity(0.11), in: Capsule())
        }.buttonStyle(.plain).foregroundStyle(session.vaultStyle.effectiveAccent)
          .accessibilityLabel("Insert suggestion, \(preview.insertion)")
          .help("Click or press Tab to insert")
        Spacer(minLength: 4)
        Button("Dismiss suggestion", systemImage: "xmark") { hideSuggestions = true }
          .buttonStyle(.borderless).labelStyle(.iconOnly).help("Dismiss suggestion (Esc)")
      } else {
        Group {
          if pendingPrediction && pendingWords != nil {
            Label("Suggesting on this Mac…", systemImage: "sparkles")
          } else if showsSlash || completion != nil {
            Label("Choose with ↑ ↓, then press Return", systemImage: "return")
          } else if line.isListItem {
            Label("Return adds an item. Return again ends the list.", systemImage: "list.bullet")
          } else {
            Label("Type / for blocks or [[ to link a note", systemImage: "keyboard")
          }
        }.lineLimit(1).foregroundStyle(.secondary)
        Spacer(minLength: 0)
      }
    }
    .font(.callout).padding(.horizontal, 15)
    .frame(maxWidth: .infinity).frame(height: 36)
    .overlay(alignment: .top) { Divider().opacity(0.65) }
  }

  private func suggestWords(_ request: WordRequest?) async {
    pendingPrediction = false
    wordRequest = nil
    words = nil
    guard let request else { return }
    do {
      try await Task.sleep(for: .milliseconds(115))
      guard !Task.isCancelled, request == pendingWords else { return }
      let hints = await session.writingHints(paragraph: request.paragraph, before: request.block,
                                             personalised: request.personalised)
      guard !Task.isCancelled, request == pendingWords else { return }
      if let result = hints.local ?? BlockTextView.completePartialWord(request.paragraph) {
        words = result; wordRequest = request
        return
      }
      guard WritingSuggestion.wantsWords(request.paragraph) else { return }
      try await Task.sleep(for: .milliseconds(235))
      pendingPrediction = true
      defer { if pendingWords == request { pendingPrediction = false } }
      guard !Task.isCancelled, request == pendingWords else { return }
      let answer = try await AssistantEngine.shared.nextWords(before: hints.prompt, paragraph: request.paragraph)
      try Task.checkCancellation()
      guard pendingWords == request else { return }
      session.writingIssue = nil
      words = WritingSuggestion.proposedWords(answer, after: request.paragraph)
      wordRequest = request
    } catch is CancellationError { }
    catch AssistantFailure.busy { }
    catch { if !Task.isCancelled { session.writingIssue = error.localizedDescription } }
  }

  @ViewBuilder private func display(_ block: MarkdownBlock, item: WritingLine) -> some View {
    let line = block.source
    if block.isCode {
      Text(line).font(.system(.callout, design: .monospaced))
        .textSelection(.enabled)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 4))
    } else if let recall = RecallBlock(line) {
      RecallRow(block: recall) { text in session.replace(block, with: text) }
        .id(line)
    } else if let source = PageImageReference(line, note: note, vault: session.vault) {
      VStack(alignment: .leading, spacing: 6) {
        PageImage(source: source, revision: session.catalogRevision)
        if MobileSketch.recognizes(source) {
          MobileSketchAction(source: source, revision: session.catalogRevision, session: session) { markup in
            place(markup, at: .init(belowImageAt: block.id, original: block.source), focus: .after, name: "Whiteboard")
          }
        }
      }.id(source)
    } else if line.hasPrefix("#"), let heading = line.firstMatch(of: NotePatterns.current.title) {
      inline(String(heading.output.2)).font(font(line)).accessibilityAddTraits(.isHeader)
    } else if case .task(let checked) = item.marker {
      HStack(alignment: .firstTextBaseline, spacing: 7) {
        Toggle(item.content(of: line), isOn: Binding(
          get: { checked },
          set: { _ in if let changed = item.toggled(line) { session.replace(block, with: changed) } }
        )).toggleStyle(NoteCheckStyle())
        inline(item.content(of: line))
          .strikethrough(checked)
          .foregroundStyle(checked ? AnyShapeStyle(.secondary) : AnyShapeStyle(.foreground))
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { edit(block, mouse: NSEvent.mouseLocation) }
      }
    } else if line.hasPrefix("> ") {
      inline(String(line.dropFirst(2)))
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    } else if line == "***" || line == "---" {
      Divider().padding(.vertical, 7)
    } else if item.isListItem {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        markerView(item, source: line) { _ in }
        inline(item.content(of: line))
      }
    } else {
      inline(line)
    }
  }

  @ViewBuilder private func markerView(_ item: WritingLine, source: String, toggle: @escaping (String) -> Void) -> some View {
    switch item.marker {
    case .task(let checked):
      Toggle(item.content(of: source).isEmpty ? "Checklist item" : item.content(of: source), isOn: Binding(
        get: { checked }, set: { _ in if let changed = item.toggled(source) { toggle(changed) } }
      )).toggleStyle(NoteCheckStyle())
    case .bullet: Text("•").foregroundStyle(.secondary)
    case .number(let number): Text(number).monospacedDigit().foregroundStyle(.secondary)
    case .quote: Image(systemName: "quote.opening").font(.caption).foregroundStyle(session.vaultStyle.effectiveAccent)
    case .heading, .text: EmptyView()
    }
  }

  private func moveCaret(from block: MarkdownBlock, forward: Bool) -> Bool {
    let page = session.pageSnapshot
    let rows = page.rows
    guard let index = page.index(at: block.id) else { return false }
    let target = forward ? rows.dropFirst(index + 1).first(where: { !$0.source.isEmpty })
                         : rows.prefix(index).last(where: { !$0.source.isEmpty })
    guard let target else { return false }
    edit(target, selected: NSRange(location: forward ? 0 : target.length, length: 0))
    return true
  }

  private func font(_ line: String) -> Font {
    if line.hasPrefix("# ") { return .system(size: 34, weight: .bold, design: typeface.design) }
    if line.hasPrefix("## ") { return .system(size: 21, weight: .semibold, design: typeface.design) }
    if line.hasPrefix("###") { return .system(size: 17, weight: .semibold, design: typeface.design) }
    return .system(size: 16, weight: .regular, design: typeface.design)
  }

  private func inline(_ value: String) -> Text {
    if let styled = presentation.inline(value) { return Text(styled) }
    return Text(verbatim: value)
  }

  private func accept(_ suggestion: WritingSuggestion) {
    guard let value = suggestion.accepting(in: visibleDraft) else { return }
    if personalised, wordRequest?.note == note, wordRequest?.block == active,
       wordRequest?.paragraph == visibleDraft, words == suggestion {
      session.learnPhrase(paragraph: visibleDraft, insertion: suggestion.insertion)
    }
    let source = line.prefix + value
    updateDraft(source, action: "Accept Suggestion")
    setCaret(NSRange(location: source.utf16.count, length: 0))
    focusedBlock = active
  }

  private var canSuggest: Bool {
    writingSuggestions && !voice.busy && !isComposing && !activeCode && !hideSuggestions && active != nil &&
      focusedBlock == active && namingTitle != active && completion == nil &&
      selectedRange == NSRange(location: draft.utf16.count, length: 0)
  }

  private var preview: WritingSuggestion? {
    guard canSuggest else { return nil }
    if let instant = WritingSuggestion.instant(visibleDraft) { return instant }
    guard let wordRequest, wordRequest == pendingWords else { return nil }
    return words
  }

  private var pendingWords: WordRequest? {
    guard let active, canSuggest, visibleDraft.count <= 4096, !visibleDraft.hasPrefix("/"),
          (WritingSuggestion.wantsWords(visibleDraft) || (visibleDraft.last?.isLetter == true && visibleDraft.count >= 3)),
          WritingSuggestion.instant(visibleDraft) == nil else { return nil }
    return WordRequest(note: note, block: active, paragraph: visibleDraft, personalised: personalised)
  }

  private var showsSlash: Bool {
    !activeCode && !hideSuggestions && draft.hasPrefix("/") &&
      !(writingSuggestions && ["/date", "/today"].contains(draft.lowercased()))
  }
  private var selectedSlash: BlockKind? {
    let options = slashMatches
    guard !options.isEmpty else { return nil }
    return options[((suggestion % options.count) + options.count) % options.count]
  }
  private var slashMatches: [BlockKind] { BlockKind.matches(draft) }

  private var slashPalette: some View {
    let options = slashMatches
    let selected = options.isEmpty ? nil : options[((suggestion % options.count) + options.count) % options.count]
    let index = selected.flatMap { options.firstIndex(of: $0) } ?? 0
    let start = max(0, min(index - 2, options.count - 6))
    return VStack(alignment: .leading, spacing: 1) {
      if options.isEmpty { Text("No matching blocks").font(.callout).foregroundStyle(.secondary).padding(6) }
      ForEach(options.dropFirst(start).prefix(6)) { kind in
        Button {
          insert(kind, replacingSlash: true)
        } label: {
          HStack {
            WritingSymbol(symbol: kind.symbol, tint: kind.tint, size: 21)
            Text(kind.rawValue)
            Spacer()
            if kind == selected { Image(systemName: "return").font(.caption).foregroundStyle(.secondary) }
          }.padding(.horizontal, 6).padding(.vertical, 2)
            .background(kind == selected ? session.vaultStyle.effectiveAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.borderless)
      }
      if options.count > 6 {
        HStack {
          Text("\(index + 1) of \(options.count)").monospacedDigit()
          Spacer()
          Button("Previous", systemImage: "chevron.up") { suggestion -= 1 }.labelStyle(.iconOnly)
          Button("Next", systemImage: "chevron.down") { suggestion += 1 }.labelStyle(.iconOnly)
        }.buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 4)
      }
    }
    .padding(5).frame(maxWidth: 235)
    .workspaceGlass(radius: 11)
  }

  private var addMenu: some View {
    Menu {
      ForEach(BlockKind.sections) { section in
        Menu(section.id) {
          ForEach(section.blocks) { kind in
            Button(kind.rawValue, systemImage: kind.symbol) { insert(kind) }
          }
        }
      }
    } label: { Label("Add block", systemImage: "plus.circle").labelStyle(.iconOnly) }
    .accessibilityLabel("Add block").help("Insert a block")
    .menuStyle(.borderlessButton).fixedSize()
  }

  private var lineEnding: String {
    session.text.first(where: \.isNewline).map { String($0) } ?? "\n"
  }

  private func handle(_ action: StudioCommand) {
    switch action {
    case .nesting(let indent):
      guard let active, session.note == note, !activeCode, !isComposing,
            session.pageSnapshot.row(at: active)?.source.utf8.elementsEqual(draft.utf8) == true else { return }
      guard let change = ListOutline.adjust(session.text, at: active, indent: indent) else {
        session.error = indent ? "Start a second list item before indenting. Keep code examples outside the item." :
          "This item can’t move further left."
        return
      }
      let previous = selectedRange
      session.changeStructure(change.text, undo: undo, action: indent ? "Indent List" : "Outdent List")
      draft = change.line
      setCaret(NSRange(location: max(0, previous.location + change.delta), length: previous.length))
      hideSuggestions = true
    case .findHere:
      guard !isComposing else { return }
      if findRequest == nil, active != nil, selection.length > 0, selection.length < 256,
         let range = Range(selection, in: visibleDraft) {
        findQuery = String(visibleDraft[range])
      }
      findRequest = UUID()
    case .insert(let kind): insert(kind)
    case .markup(let value): put(value, editAfter: false)
    case .format(let style):
      guard active != nil else { put(style.prefix, editAfter: true); return }
      guard !activeCode, !isComposing,
            let change = style.applying(to: draft, selection: selectedRange) else { return }
      namingTitle = nil
      if draft != change.source { updateDraft(change.source, action: "Change Paragraph Style") }
      if draft == change.source { setCaret(change.selection) }
    case .inline(let style):
      guard active != nil, !activeCode, !isComposing,
            let change = style.toggling(in: draft, selection: selectedRange) else { return }
      updateDraft(change.source, action: style.rawValue)
      if draft == change.source { setCaret(change.selection) }
    case .attach: insert(.file)
    case .linkBoard: insert(.importBoard)
    }
  }

  private func insert(_ kind: BlockKind, replacingSlash: Bool = false, droppingAt offset: Int? = nil) {
    guard session.note == note, !isComposing else { return }
    let anchor = BlockDestination(at: offset ?? active, replacing: replacingSlash ? draft : nil)
    let request = InsertRequest(anchor: anchor, revision: session.textRevision, kind: kind)
    switch kind {
    case .diagram, .illustration, .formula, .flashcard, .source:
      deferredInsert = request
    case .browser:
      if replacingSlash { updateDraft("") }
      session.openResearch()
    case .file, .importBoard, .whiteboard:
      guard let vault = session.vault else { return }
      do {
        if kind == .whiteboard {
          let title = session.pageSnapshot.headings.first(where: { $0.source.hasPrefix("# ") })
            .map { String($0.source.dropFirst(2)) } ?? session.title
          commit(try VelinBoardLink.create(in: vault, beside: note, title: title, theme: session.vaultStyle.look.preset,
                                           dark: canvasScheme == .dark), for: request)
          return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        if kind == .importBoard {
          panel.allowedContentTypes = ["engboard", "kadboard", "excalidraw"].compactMap { UTType(filenameExtension: $0) }
          panel.message = "Choose a Velin board or an Excalidraw drawing. External boards are copied into this vault. Excalidraw drawings open as new Velin boards."
        }
        guard panel.runModal() == .OK, let picked = panel.url, session.note == note else { return }
        let markup = try kind == .importBoard ? VelinBoardLink.importBoard(from: picked, in: vault, beside: note)
                                              : NoteFiles.attach(picked, to: note, in: vault)
        commit(markup, for: request)
      } catch { session.error = error.localizedDescription }
    default:
      commit(kind.markup(), for: request)
    }
  }

  private func finishInsert() {
    guard let (markup, request) = acceptedInsert else { return }
    acceptedInsert = nil
    commit(markup, for: request)
  }

  private func commit(_ value: String, for request: InsertRequest) {
    guard session.note == note, session.textRevision == request.revision else {
      session.error = "The note changed while Insert was open. Choose where to insert it again."
      return
    }
    place(value, at: request.anchor, focus: request.kind.placement, name: request.kind.rawValue)
  }

  private func put(_ value: String, editAfter: Bool) {
    place(value, at: .init(at: active), focus: editAfter ? .line(0) : .none, name: "Block")
  }

  @discardableResult private func place(_ value: String, at anchor: BlockDestination, focus: BlockPlacement.Focus, name: String) -> Bool {
    guard session.note == note, let edit = BlockPlacement(in: session.text, at: anchor, insert: value, focus: focus) else {
      session.error = "That paragraph changed. Click a line and insert again."
      return false
    }
    let old = (session.text as NSString).substring(with: edit.range)
    let delta = PageEdits.Edit(before: old, after: edit.replacement, offset: edit.range.location)
    session.changeStructure(edit.source, undo: undo, action: "Insert \(name)", edit: delta)
    namingTitle = nil
    activeCode = edit.isCode
    hideSuggestions = false
    suggestion = 0
    draft = edit.draft
    active = edit.caret
    if active != nil { setCaret(NSRange(location: edit.draft.utf16.count, length: 0)) }
    if !reduceMotion { inserted = edit.firstLine }
    return true
  }

  private var selectedRange: NSRange {
    let text = visibleDraft
    if let view = NSApp.keyWindow?.firstResponder as? BlockTextView, view.string.utf8.elementsEqual(text.utf8) {
      let range = view.selectedRange()
      if range.location != NSNotFound && NSMaxRange(range) <= text.utf16.count { return line.sourceRange(range) }
    }
    if selection.location != NSNotFound, NSMaxRange(selection) <= text.utf16.count { return line.sourceRange(selection) }
    return NSRange(location: draft.utf16.count, length: 0)
  }

  private func splitParagraph(_ block: MarkdownBlock, at caret: NSRange? = nil) {
    guard active == block.id else { return }
    let range = caret ?? selectedRange
    guard Range(range, in: draft) != nil else { return }
    let line = draft as NSString
    let left = line.substring(to: range.location)
    let right = line.substring(from: NSMaxRange(range))
    let next = block.isCode ? "" : WritingContinuation.prefix(for: left)
    if !next.isEmpty, right.isEmpty, left.trimmingCharacters(in: .whitespaces) == draft.trimmingCharacters(in: .whitespaces),
      left.firstMatch(of: NotePatterns.current.emptyList) != nil {
      updateDraft("")
      return
    }
    let ending = block.separator.isEmpty ? lineEnding : block.separator
    // A blank Markdown line separates independent prose blocks in other vault editors too.
    let keepTogether = block.isCode || !next.isEmpty || left.isEmpty
      || left.firstMatch(of: NotePatterns.current.forceNewLine) != nil
    let separator = keepTogether ? ending : ending + ending
    // The SwiftUI row captured by the Return key can predate the final keystroke.
    guard session.changeParagraph(in: note, at: block.id, original: draft, with: left + separator + next + right,
                                  undo: undo, action: "New Paragraph") else { return }
    active = block.id + left.utf16.count + separator.utf16.count
    activeCode = block.isCode
    draft = next + right
    setCaret(NSRange(location: next.utf16.count, length: 0))
  }

  private func edit(_ block: MarkdownBlock, mouse: NSPoint? = nil, selected: NSRange? = nil) {
    activeCode = block.isCode
    draft = block.source
    suggestion = 0
    hideSuggestions = false
    active = block.id
    setCaret(selected ?? NSRange(location: block.length, length: 0), mouse: mouse)
  }

  private func setCaret(_ range: NSRange, mouse: NSPoint? = nil) {
    guard active != nil, range.location != NSNotFound else { return }
    let actual = line.visibleRange(range, contentLength: visibleDraft.utf16.count)
    selection = actual
    caret = ParagraphCaret(range: actual, point: mouse)
    focusedBlock = active
  }

  private var completion: WikiCompletion? {
    guard active != nil, !hideSuggestions else { return nil }
    let range = selectedRange
    guard range.length == 0, range.location <= draft.utf16.count else { return nil }
    let caret = String.Index(utf16Offset: range.location, in: draft)
    return WikiCompletion.at(caret, in: draft)
  }

  private func insertLink(_ page: NoteFile) {
    guard let index = session.wikiIndex, let completion, session.indexedNote(page.url) != nil else { return }
    let link = WikiCompletion.link(to: page, from: note, in: index)
    let prefix = draft[..<completion.range.lowerBound]
    let value = String(prefix) + link + draft[completion.range.upperBound...]
    let offset = prefix.utf16.count + link.utf16.count
    updateDraft(value)
    setCaret(NSRange(location: offset, length: 0))
  }

  private func updateDraft(_ value: String, continueOnNextLine: Bool = false, action: String? = nil) {
    guard let active, session.changeParagraph(in: note, at: active, original: draft, with: value,
                                               undo: undo, action: action ?? "Edit Paragraph") else { return }
    hideSuggestions = false
    suggestion = 0
    draft = value
    if continueOnNextLine {
      draft = ""
      self.active = active + value.utf16.count
    } else if value.contains(where: \.isNewline) {
      self.active = nil
    }
  }

  @ViewBuilder private var backlinks: some View {
    let linked = session.backlinks
    if linked.isEmpty {
      Text("No notes link here yet.").foregroundStyle(.secondary).padding(.top, 5)
    } else {
      ForEach(linked) { page in
        Button(page.title, systemImage: "arrow.up.left") { session.openLinkedPage(page.url) }
          .buttonStyle(.link)
          .padding(.vertical, 3)
      }
    }
  }

  private func open(_ url: URL) -> OpenURLAction.Result {
    if url.scheme == "aether-note",
      let entries = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      let target = entries.first(where: { $0.name == "target" })?.value
    {
      session.follow(target, anchor: entries.first(where: { $0.name == "anchor" })?.value)
      return .handled
    }
    if ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
      return .systemAction
    }
    if url.scheme == nil,
      let relative = URLComponents(url: url, resolvingAgainstBaseURL: false)
    {
      let path = relative.path
      if path.isEmpty || path.lowercased().hasSuffix(".md") {
        let target = path.isEmpty || path.hasPrefix("/") ? path : "./" + path
        session.follow(target, anchor: relative.fragment)
        return .handled
      }
      if let vault = session.vault,
        let asset = NoteFiles.localAttachment(path, beside: note, in: vault)
      {
        NSWorkspace.shared.activateFileViewerSelecting([asset])
        return .handled
      }
    }
    return .discarded
  }
}
