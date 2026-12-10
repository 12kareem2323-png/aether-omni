import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MarkdownPage: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let typeface: PageTypeface
  let wide: Bool
  @State private var active: Int?
  @State private var draft = ""
  @State private var activeCode = false
  private var line: WritingLine { WritingLine(draft, code: activeCode) }
  private var visibleDraft: String { line.content(of: draft) }
  @State private var namingTitle: Int?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var selection: TextSelection?
  @State private var hovered: Int?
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
  @State private var showBacklinks = false
  @State private var visual: StudyVisualKind?
  @State private var visualSlash = false
  @State private var blockMotion: BlockDragAppearance = .idle
  @FocusState private var focusedBlock: Int?

  var body: some View {
    let blocks = MarkdownBlock.parse(session.text)
    let queries = VaultQuery.fences(in: blocks)
    let headings = blocks.filter { !$0.isCode && $0.source.firstMatch(of: /^#{1,6}\s+\S/) != nil }
    let firstEmpty =
      blocks.allSatisfy { $0.source.trimmingCharacters(in: .whitespaces).isEmpty }
      ? blocks.first?.id : nil
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: session.vaultStyle.spacing.points) {
          ForEach(blocks) { block in
            if let query = queries[block.id] {
              VaultQueryResults(session: session, query: query)
            }
            blockRow(block, showPrompt: block.id == firstEmpty)
              .modifier(BlockDragRow(offset: block.id, appearance: $blockMotion))
              .anchorPreference(key: NoteRowAnchors.self, value: .bounds) { [block.id: $0] }
              .id(block.id)
          }
          Button { continueWriting(blocks) } label: {
            HStack(spacing: 7) {
              Image(systemName: "text.cursor")
              Text("Continue writing")
            }.font(.callout).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
              .padding(.leading, 21).contentShape(Rectangle())
          }.buttonStyle(.plain).help("Place the cursor at the end of the note")
          ClassBriefCard(session: session, note: note)
          DisclosureGroup("Backlinks", isExpanded: $showBacklinks) {
            if showBacklinks { backlinks }
          }
          .font(.subheadline.weight(.medium))
          .padding(.top, 24)
        }
        .frame(maxWidth: wide ? .infinity : session.vaultStyle.measure.points, alignment: .leading)
        .padding(.horizontal, 34)
        .padding(.vertical, 34)
        .frame(maxWidth: .infinity)
      }
      .modifier(InlineBlockMoves(session: session, note: note, appearance: $blockMotion))
      .safeAreaInset(edge: .top, spacing: 0) {
        HStack {
          ViewThatFits(in: .horizontal) {
            pageHeader
            Image(systemName: "note.text").foregroundStyle(session.vaultStyle.effectiveAccent)
          }
          writingControls
          Spacer(minLength: 12)
          if !headings.isEmpty {
            Menu {
              ForEach(headings) { heading in
                Button(
                  String(
                    heading.source.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))
                ) {
                  withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    scroll.scrollTo(heading.id, anchor: .top)
                  }
                }
              }
            } label: { Label("Outline", systemImage: "list.bullet.indent").labelStyle(.iconOnly) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Outline").help("Jump to a heading")
          }
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { DocumentStatus(session: session, note: note) }
            Image(systemName: session.isDirty ? "pencil.circle" : "checkmark.circle")
              .accessibilityLabel(session.isDirty ? "Unsaved edits" : "Saved locally")
          }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .workspaceGlass(radius: 14)
        .padding(.horizontal, 10).padding(.vertical, 5)
      }
      .font(.system(size: 15, design: typeface.design))
      .defaultScrollAnchor(.top)
      .onReceive(session.pageCommands) { handle($0) }
      .sheet(item: $visual) { kind in
        StudyVisualSheet(session: session, note: note, kind: kind) { value in
          put(value, editAfter: false, replacingSlash: visualSlash && draft.hasPrefix("/"))
        }
      }
      .onAppear {
        if session.firstTypingNote == note, let title = blocks.first {
          session.firstTypingNote = nil
          namingTitle = title.id
          draft = title.source
          active = title.id
        }
      }
      .onDisappear { session.hasActiveParagraph = false }
      .environment(\.openURL, OpenURLAction { url in open(url) })
      .onChange(of: session.anchor, initial: true) { _, anchor in
        guard let anchor else { return }
        if let block = blocks.first(where: {
          $0.anchor?.localizedCaseInsensitiveCompare(anchor) == .orderedSame
        }) {
          scroll.scrollTo(block.id, anchor: .top)
        }
        session.anchor = nil
      }
      .onChange(of: session.arrangementRevision) { _, _ in
        active = nil
        selection = nil
        draft = ""
      }
      .onChange(of: active) { _, id in
        if namingTitle != id { namingTitle = nil }
        session.editingLineOffset = id
        session.hasActiveParagraph = id != nil
        if let id {
          scroll.scrollTo(id, anchor: nil)
          focusedBlock = id
        }
      }
    }
  }

  private var pageHeader: some View {
    Label(note.deletingLastPathComponent().lastPathComponent, systemImage: "folder")
      .font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(.secondary)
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
        Toggle("Writing Suggestions", isOn: $writingSuggestions)
      } label: { Label("Text style", systemImage: "textformat").labelStyle(.iconOnly) }
      .accessibilityLabel("Text style").help("Choose a paragraph or text style")
      Button {
        applyStyle(.task)
      } label: { Image(systemName: "checklist") }
        .accessibilityLabel("Checklist").help("Start a checklist or change the active paragraph")
      addMenu
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).buttonStyle(.borderless)
      .fixedSize().foregroundStyle(session.vaultStyle.effectiveAccent)
  }

  private func continueWriting(_ blocks: [MarkdownBlock]) {
    if let last = blocks.last, last.source.isEmpty { edit(last); return }
    let ending = lineEnding
    let separator = session.text.isEmpty ? "" : ending + ending
    session.changeText(session.text + separator)
    draft = ""
    activeCode = false
    active = session.text.utf16.count
    setCaret(NSRange(location: 0, length: 0))
  }

  private func applyStyle(_ style: ParagraphStyle) {
    guard active != nil && !activeCode else { put(style.prefix, editAfter: true); return }
    namingTitle = nil
    handle(.format(style))
  }

  @ViewBuilder private func blockRow(_ block: MarkdownBlock, showPrompt: Bool) -> some View {
    if active == block.id, namingTitle == block.id {
      TextField("Title", text: Binding(
        get: { String(draft.dropFirst(2)) },
        set: { updateDraft("# " + $0) }
      ))
      .textFieldStyle(.plain)
      .font(font("# "))
      .focused($focusedBlock, equals: block.id)
      .padding(.leading, 21)
      .accessibilityLabel("Page title")
      .onAppear { focusedBlock = block.id }
      .onSubmit {
        namingTitle = nil
        splitParagraph(block, at: NSRange(location: draft.utf16.count, length: 0))
      }
      .onExitCommand { active = nil }
    } else if active == block.id {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          markerView(line, source: draft) { replacement in
            let caret = selectedRange
            updateDraft(replacement)
            setCaret(caret)
          }
          TextField(
            line.marker == .task(false) ? "Checklist item" : "Write something…",
            text: Binding(get: { visibleDraft }, set: { updateDraft(line.prefix + $0) }),
            selection: $selection, axis: .vertical
          )
          .textFieldStyle(.plain)
          .font(font(block.source))
          .focused($focusedBlock, equals: block.id)
          .onAppear {
            // The previous field is removed when Return splits a paragraph.
            // Request focus after the new native field joins the responder chain.
            let id = block.id
            Task { @MainActor in
              await Task.yield()
              if active == id { focusedBlock = id }
            }
          }
          .accessibilityLabel("Edit block")
          .onKeyPress(keys: [.tab]) { press in
            guard press.modifiers.intersection([.shift, .command, .control, .option]).isEmpty,
                  let preview else { return .ignored }
            accept(preview)
            return .handled
          }
          .onKeyPress(.escape) {
            if completion != nil || showsSlash || preview != nil { hideSuggestions = true } else { active = nil }
            return .handled
          }
          .onKeyPress(.downArrow) {
            guard !block.isCode, completion != nil || showsSlash else { return .ignored }
            suggestion += 1
            return .handled
          }
          .onKeyPress(.upArrow) {
            guard !block.isCode, completion != nil || showsSlash else { return .ignored }
            suggestion -= 1
            return .handled
          }
          .background {
            WritingBoundaryKeys(visibleText: visibleDraft) { key in
              guard active == block.id, !showsSlash, completion == nil else { return false }
              if key == 48 {
                guard let preview else { return false }
                accept(preview)
                return true
              }
              if key != 51 { return moveCaret(from: block, forward: key == 124) }
              guard !line.prefix.isEmpty else { return false }
              updateDraft(visibleDraft)
              setCaret(NSRange(location: 0, length: 0))
              return true
            }.allowsHitTesting(false).accessibilityHidden(true)
          }
          .onKeyPress(keys: [.return]) { press in
            guard press.modifiers.intersection([.shift, .option, .command, .control]).isEmpty else { return .ignored }
            if completion != nil, !block.isCode {
              session.pickPage.send(.link)
              return .handled
            }
            if showsSlash, let kind = selectedSlash {
              insert(kind, replacingSlash: true)
            } else {
              splitParagraph(block)
            }
            return .handled
          }
        }.padding(.leading, 21).padding(.vertical, 2)
        if let preview {
          Button { accept(preview) } label: {
            HStack(spacing: 7) {
            Image(systemName: "arrow.right.to.line")
            Text(preview.insertion.trimmingCharacters(in: .whitespaces)).lineLimit(2)
            Text("Tab").font(.caption2.monospaced()).padding(.horizontal, 4)
              .overlay(RoundedRectangle(cornerRadius: 3).stroke(.secondary.opacity(0.45)))
          }
            .font(.callout).padding(.horizontal, 8).padding(.vertical, 4)
            .background(session.vaultStyle.effectiveAccent.opacity(0.12), in: Capsule())
          }.buttonStyle(.plain).foregroundStyle(session.vaultStyle.effectiveAccent).padding(.leading, 21)
          .accessibilityLabel("Suggestion: \(preview.insertion)")
          .accessibilityHint("Press Tab or click to insert.")
        } else if showsSlash {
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
      .task(id: pendingWords) {
        let request = pendingWords
        wordRequest = nil
        words = nil
        guard let request else { return }
        do {
          try await Task.sleep(for: .milliseconds(850))
          let preceding = session.text as NSString
          let end = min(request.block, preceding.length)
          let start = max(0, end - 220)
          let context = session.writingContext(paragraph: request.paragraph,
            preceding: preceding.substring(with: NSRange(location: start, length: end - start)),
            personalised: request.personalised)
          let answer = try await AssistantEngine.shared.nextWords(before: context, paragraph: request.paragraph)
          try Task.checkCancellation()
          guard pendingWords == request else { return }
          words = WritingSuggestion.proposedWords(answer, after: request.paragraph)
          wordRequest = request
        } catch { /* A busy assistant or a new keystroke simply leaves the field clear. */ }
      }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: completion != nil)
    } else if !block.isCode, let vault = session.vault,
      let board = VelinBoardLink.resolve(block.source, in: vault, beside: note) {
      let limitMotion = reduceMotion
      VelinBoardEmbed(url: board).id(board)
        .scrollTransition(.interactive, axis: .vertical) { view, phase in
          view.opacity(limitMotion || phase.isIdentity ? 1 : 0.87)
            .scaleEffect(limitMotion || phase.isIdentity ? 1 : 0.987)
        }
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
      HStack(alignment: .top, spacing: 7) {
        Button {
          edit(block)
        } label: {
          Image(systemName: "pencil").font(.caption2).frame(width: 14, height: 19)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Edit block")
        .accessibilityLabel("Edit block")
        .opacity(hovered == block.id ? 1 : 0)
        if block.isCode || RecallBlock(block.source) != nil || block.source.contains("](") || block.source.contains("[[")
          || WritingLine(block.source).isTask {
          display(block).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          display(block)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { edit(block, mouse: NSEvent.mouseLocation) }
        }
      }
      .onHover { inside in
        if inside { hovered = block.id } else if hovered == block.id { hovered = nil }
      }
    }
  }

  @ViewBuilder private func display(_ block: MarkdownBlock) -> some View {
    let line = block.source
    if block.isCode {
      Text(line).font(.system(.callout, design: .monospaced))
        .textSelection(.enabled)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 4))
    } else if let recall = RecallBlock(line) {
      RecallRow(block: recall) { text in session.replace(block, with: text) }
    } else if let image = localImage(line) {
      Image(nsImage: image.0).resizable().scaledToFit()
        .frame(maxHeight: 350)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityLabel(image.1)
    } else if let heading = line.firstMatch(of: /^(#{1,6}) (.*)$/) {
      inline(String(heading.output.2)).font(font(line)).accessibilityAddTraits(.isHeader)
    } else if case .task(let checked) = WritingLine(line).marker {
      let item = WritingLine(line)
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
    } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
      inline("•  " + line.dropFirst(2))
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
    let rows = MarkdownBlock.parse(session.text)
    guard let index = rows.firstIndex(where: { $0.id == block.id }) else { return false }
    let target = forward ? rows.dropFirst(index + 1).first(where: { !$0.source.isEmpty })
                         : rows.prefix(index).last(where: { !$0.source.isEmpty })
    guard let target else { return false }
    edit(target, selected: NSRange(location: forward ? 0 : target.length, length: 0))
    return true
  }

  private func localImage(_ line: String) -> (NSImage, String)? {
    guard let vault = session.vault,
      let match = line.firstMatch(of: /^!\[([^\]]*)\]\((.+)\)$/)
    else { return nil }
    let raw = String(match.output.2).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
    guard let path = URLComponents(string: raw), path.scheme == nil, path.host == nil,
      let asset = NoteFiles.localAttachment(path.path, beside: note, in: vault),
      (try? asset.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max) ?? .max <= 20_000_000,
      let type = UTType(filenameExtension: asset.pathExtension), type.conforms(to: .image),
      let image = NSImage(contentsOf: asset)
    else { return nil }
    let label = String(match.output.1)
    return (image, label.isEmpty ? asset.lastPathComponent : label)
  }

  private func font(_ line: String) -> Font {
    if line.hasPrefix("# ") { return .system(size: 34, weight: .bold, design: typeface.design) }
    if line.hasPrefix("## ") { return .system(.title2, design: typeface.design, weight: .semibold) }
    if line.hasPrefix("###") { return .system(.headline, design: typeface.design) }
    return .system(size: 15, weight: .regular, design: typeface.design)
  }

  private func inline(_ value: String) -> Text {
    let source = WikiLink.preview(value)
    if let styled = try? AttributedString(
      markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    {
      return Text(styled)
    }
    return Text(value)
  }

  private func accept(_ suggestion: WritingSuggestion) {
    guard let value = suggestion.accepting(in: visibleDraft) else { return }
    if personalised, wordRequest?.note == note, wordRequest?.block == active,
       wordRequest?.paragraph == visibleDraft, words == suggestion {
      session.learnPhrase(paragraph: visibleDraft, insertion: suggestion.insertion)
    }
    let source = line.prefix + value
    updateDraft(source)
    setCaret(NSRange(location: source.utf16.count, length: 0))
    focusedBlock = active
  }

  private var canSuggest: Bool {
    writingSuggestions && !activeCode && !hideSuggestions && active != nil &&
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
    guard let active, canSuggest, WritingSuggestion.wantsWords(visibleDraft),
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
  private var slashMatches: [BlockKind] {
    let query = draft.dropFirst().trimmingCharacters(in: .whitespaces)
    return BlockKind.allCases.filter {
      query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query)
        || ($0 == .task && "checklist".localizedCaseInsensitiveContains(query))
        || ($0 == .text && "text".localizedCaseInsensitiveContains(query))
        || ($0 == .browser && "browser".localizedCaseInsensitiveContains(query))
    }
  }

  private var slashPalette: some View {
    return VStack(alignment: .leading, spacing: 1) {
      if slashMatches.isEmpty { Text("No matching blocks").font(.callout).foregroundStyle(.secondary).padding(6) }
      ForEach(slashMatches) { kind in
        Button {
          insert(kind, replacingSlash: true)
        } label: {
          HStack {
            WritingSymbol(symbol: kind.symbol, tint: kind.tint, size: 21)
            Text(kind.rawValue)
            Spacer()
            if kind == selectedSlash { Image(systemName: "return").font(.caption).foregroundStyle(.secondary) }
          }.padding(.horizontal, 6).padding(.vertical, 2)
            .background(kind == selectedSlash ? session.vaultStyle.effectiveAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.borderless)
      }
    }
    .padding(5).frame(maxWidth: 235)
    .workspaceGlass(radius: 11)
  }

  private var addMenu: some View {
    Menu {
      ForEach(BlockKind.allCases) { kind in
        Button(kind.rawValue, systemImage: kind.symbol) { insert(kind) }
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
    case .insert(let kind): insert(kind)
    case .markup(let value): put(value, editAfter: false)
    case .format(let style):
      guard active != nil else { put(style.prefix, editAfter: true); return }
      namingTitle = nil
      updateDraft(style.prefix + visibleDraft)
      setCaret(NSRange(location: draft.utf16.count, length: 0))
    case .inline(let style):
      guard active != nil else { return }
      let original = draft as NSString
      var range = selectedRange
      if range.length == 0 { range = line.sourceRange(NSRange(location: 0, length: visibleDraft.utf16.count)) }
      let selected = original.substring(with: range)
      let marker = style.marker
      let wrapped = selected.hasPrefix(marker) && selected.hasSuffix(marker)
        && selected.count >= 2 * marker.count
      let value = wrapped ? String(selected.dropFirst(marker.count).dropLast(marker.count))
        : marker + selected + marker
      updateDraft(original.replacingCharacters(in: range, with: value))
      setCaret(NSRange(location: range.location + (wrapped ? 0 : marker.utf16.count),
                      length: wrapped ? value.utf16.count : selected.utf16.count))
    case .attach, .linkBoard:
      guard let vault = session.vault else { return }
      let panel = NSOpenPanel()
      panel.canChooseDirectories = false
      if case .linkBoard = action {
        panel.allowedContentTypes = ["engboard", "kadboard", "excalidraw"].compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose a Velin board or an Excalidraw drawing. External boards are copied into this vault. Excalidraw drawings open as new Velin boards."
      }
      guard panel.runModal() == .OK, let picked = panel.url else { return }
      do {
        let markup: String
        if case .linkBoard = action {
          markup = try VelinBoardLink.importBoard(from: picked, in: vault, beside: note)
        } else {
          markup = try NoteFiles.attach(picked, to: note, in: vault)
        }
        put(markup, editAfter: false)
      } catch { session.error = error.localizedDescription }
    }
  }

  private func insert(_ kind: BlockKind, replacingSlash: Bool = false) {
    var value = kind.markdown.replacingOccurrences(of: "\n", with: lineEnding)
    if kind == .diagram || kind == .illustration {
      visualSlash = replacingSlash
      visual = kind == .diagram ? .diagram : .illustration
      return
    }
    if kind == .browser {
      if replacingSlash { updateDraft("") }
      if session.researchTab == nil { session.researchTab = ResearchTab() }
      return
    }
    if kind == .whiteboard {
      guard let vault = session.vault else { return }
      do { value = try VelinBoardLink.create(in: vault, beside: note) }
      catch { session.error = error.localizedDescription; return }
    }
    put(value, editAfter: ![.whiteboard, .recall, .table, .code, .divider].contains(kind), replacingSlash: replacingSlash)
  }

  private func put(_ value: String, editAfter: Bool, replacingSlash: Bool = false) {
    let source = session.text as NSString
    let rows = MarkdownBlock.parse(session.text)
    let row = rows.first { $0.id == active }
    let ending = lineEnding
    let range: NSRange
    let prefix: String
    if let row, replacingSlash || row.source.isEmpty {
      range = row.range
      prefix = ""
    } else if let row {
      // Insert outside a whole checklist, code fence, table or wrapped paragraph.
      let group = PageArrangement(source: session.text).summaries().first {
        Int($0.firstLineOffset) <= row.id && row.id <= Int($0.lastLineOffset)
      }
      let last = group.flatMap { group in rows.first { $0.id == Int(group.lastLineOffset) } } ?? row
      range = NSRange(location: NSMaxRange(last.range), length: 0)
      prefix = ending
    } else {
      range = NSRange(location: source.length, length: 0)
      prefix = session.text.isEmpty || session.text.last?.isNewline == true ? "" : ending
    }
    session.changeText(source.replacingCharacters(in: range, with: prefix + value))
    namingTitle = nil
    activeCode = false
    draft = editAfter ? value : ""
    active = editAfter ? range.location + prefix.utf16.count : nil
    if editAfter { setCaret(NSRange(location: value.utf16.count, length: 0)) }
  }

  private var selectedRange: NSRange {
    let text = visibleDraft
    if let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.string == text {
      let range = view.selectedRange()
      if range.location != NSNotFound && NSMaxRange(range) <= text.utf16.count { return line.sourceRange(range) }
    }
    if let selection, case .selection(let range) = selection.indices,
       range.lowerBound >= text.startIndex, range.upperBound <= text.endIndex {
      return line.sourceRange(NSRange(range, in: text))
    }
    return NSRange(location: draft.utf16.count, length: 0)
  }

  private func splitParagraph(_ block: MarkdownBlock, at caret: NSRange? = nil) {
    let source = session.text as NSString
    let current = NSRange(location: block.id, length: draft.utf16.count)
    guard active == block.id, NSMaxRange(current) <= source.length,
      source.substring(with: current).utf8.elementsEqual(draft.utf8)
    else { return }
    let range = caret ?? selectedRange
    let line = draft as NSString
    let left = line.substring(to: range.location)
    let right = line.substring(from: NSMaxRange(range))
    let next = block.isCode ? "" : WritingContinuation.prefix(for: left)
    if !next.isEmpty, right.isEmpty, left.trimmingCharacters(in: .whitespaces) == draft.trimmingCharacters(in: .whitespaces),
      left.firstMatch(of: /^\s*(?:[-*+]\s+(?:\[[ xX]\])?|\d+[.)])\s*$/) != nil {
      updateDraft("")
      return
    }
    let ending = block.separator.isEmpty ? lineEnding : block.separator
    // A blank Markdown line separates independent prose blocks in other vault editors too.
    let keepTogether = block.isCode || !next.isEmpty || left.isEmpty
      || left.firstMatch(of: /^\s*(?:#{1,6}\s|>|\|)/) != nil
    let separator = keepTogether ? ending : ending + ending
    // The SwiftUI row captured by the Return key can predate the final keystroke.
    let updated = source.replacingCharacters(in: current, with: left + separator + next + right)
    session.changeText(updated)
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
    guard let id = active else { return }
    let expectedDraft = draft
    focusedBlock = active
    Task { @MainActor in
      await Task.yield()
      guard active == id, draft == expectedDraft, NSMaxRange(range) <= draft.utf16.count else { return }
      let content = visibleDraft
      var actual = line.visibleRange(range, contentLength: content.utf16.count)
      if let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.string == content {
        if let mouse, let window = view.window {
          let point = view.convert(window.convertPoint(fromScreen: mouse), from: nil)
          actual = NSRange(location: min(view.characterIndexForInsertion(at: point), content.utf16.count), length: 0)
        }
        view.setSelectedRange(actual)
      }
      if let selected = Range(actual, in: content) {
        selection = selected.isEmpty ? TextSelection(insertionPoint: selected.lowerBound) : TextSelection(range: selected)
      }
    }
  }

  private var completion: WikiCompletion? {
    guard active != nil, !hideSuggestions else { return nil }
    let range = selectedRange
    guard range.length == 0, range.location <= draft.utf16.count else { return nil }
    let caret = String.Index(utf16Offset: range.location, in: draft)
    return WikiCompletion.at(caret, in: draft)
  }

  private func insertLink(_ page: NoteFile) {
    guard let vault = session.vault, let completion else { return }
    let index = WikiLinkIndex(vault: vault, notes: session.catalog.notes)
    let link = WikiCompletion.link(to: page, from: note, in: index)
    let prefix = draft[..<completion.range.lowerBound]
    let value = String(prefix) + link + draft[completion.range.upperBound...]
    let offset = prefix.utf16.count + link.utf16.count
    updateDraft(value)
    setCaret(NSRange(location: offset, length: 0))
  }

  private func updateDraft(_ value: String, continueOnNextLine: Bool = false) {
    guard let active else { return }
    let source = session.text as NSString
    let range = NSRange(location: active, length: draft.utf16.count)
    guard NSMaxRange(range) <= source.length, source.substring(with: range).utf8.elementsEqual(draft.utf8) else { return }
    hideSuggestions = false
    suggestion = 0
    draft = value
    session.changeText(source.replacingCharacters(in: range, with: value))
    if continueOnNextLine {
      draft = ""
      self.active = range.location + value.utf16.count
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
