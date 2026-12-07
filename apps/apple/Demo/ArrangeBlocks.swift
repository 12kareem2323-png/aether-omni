import SwiftUI

struct ArrangeBlocks: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let documentUndo: UndoManager?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var original: String
  @State private var model: PageArrangement?
  @State private var summaries: [PageBlockSummary] = []
  @State private var order: [Int] = []
  @State private var selection: Int?
  @State private var applying = false
  @State private var message: String?
  @State private var dropBefore: Int?
  @State private var rowCenters: [Int: CGFloat] = [:]
  @State private var applyTask: Task<Void, Never>?

  init(session: NotesSession, note: URL, documentUndo: UndoManager?) {
    self.session = session
    self.note = note
    self.documentUndo = documentUndo
    _original = State(initialValue: session.text)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Arrange blocks").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        Text(session.title).lineLimit(1).foregroundStyle(.secondary)
      }.padding(18)
      Divider()
      if model == nil {
        ProgressView("Reading blocks…").frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if order.isEmpty {
        ContentUnavailableView("This page is empty", systemImage: "doc")
      } else {
        List(selection: $selection) {
          ForEach(order, id: \.self) { id in
            let block = summaries[id]
            HStack(spacing: 12) {
              Image(systemName: block.kind.symbol).foregroundStyle(.indigo)
                .frame(width: 30, height: 30)
                .background(.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
              VStack(alignment: .leading, spacing: 2) {
                Text(block.displayTitle).lineLimit(1)
                Text(
                  block.lineCount > 1
                    ? "\(block.kind.label) · \(block.lineCount) lines" : block.kind.label
                )
                .font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary).frame(width: 30, height: 34)
                .contentShape(Rectangle()).help("Drag to move this block")
                .highPriorityGesture(handleDrag(id))
                .accessibilityHidden(true)
            }
            .padding(.vertical, 3).contentShape(Rectangle()).tag(id)
            .background {
              GeometryReader { geometry in
                Color.clear.preference(
                  key: RowCenters.self,
                  value: [id: geometry.frame(in: .named("blockList")).midY])
              }
            }
            .overlay(alignment: .top) {
              if dropBefore == id {
                Rectangle().fill(.tint).frame(height: 2).allowsHitTesting(false)
              }
            }
            .overlay(alignment: .bottom) {
              if dropBefore == -1 && order.last == id {
                Rectangle().fill(.tint).frame(height: 2).allowsHitTesting(false)
              }
            }
            .accessibilityAction(named: "Move up") { shift(id, by: -1) }
            .accessibilityAction(named: "Move down") { shift(id, by: 1) }
          }
          .onMove(perform: move)
        }
        .coordinateSpace(name: "blockList")
        .onPreferenceChange(RowCenters.self) { rowCenters = $0 }
        .listStyle(.inset).accessibilityLabel("Page blocks in reading order")
        .scrollContentBackground(.hidden)
        .disabled(applying)
      }
      if let message {
        Label(message, systemImage: "exclamationmark.circle").font(.callout)
          .padding(.horizontal, 18).padding(.vertical, 8)
      }
      Divider()
      HStack(spacing: 8) {
        Button("Move up", systemImage: "arrow.up") { if let selection { shift(selection, by: -1) } }
          .keyboardShortcut(.upArrow, modifiers: .option)
          .disabled(!canShift(-1)).help("Move selected block up (⌥↑)")
        Button("Move down", systemImage: "arrow.down") {
          if let selection { shift(selection, by: 1) }
        }
        .keyboardShortcut(.downArrow, modifiers: .option)
        .disabled(!canShift(1)).help("Move selected block down (⌥↓)")
        Spacer()
        Button("Cancel") {
          applyTask?.cancel()
          dismiss()
        }.keyboardShortcut(.cancelAction)
        Button("Apply") { apply() }.keyboardShortcut(.defaultAction)
          .disabled(applying || order.elementsEqual(summaries.indices))
      }
      .padding(10)
      .workspaceGlass(radius: 14)
      .padding(8)
    }
    .frame(width: 480, height: 425)
    .background { WorkspaceBackdrop() }
    .onDisappear { applyTask?.cancel() }
    .task {
      let source = original
      let (parsed, rows) = await Task.detached(priority: .userInitiated) {
        let parsed = PageArrangement(source: source)
        return (parsed, parsed.summaries())
      }.value
      guard !Task.isCancelled else { return }
      model = parsed
      summaries = rows
      order = Array(rows.indices)
      selection = order.first
    }
  }

  private func handleDrag(_ id: Int) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named("blockList"))
      .onChanged { gesture in
        selection = id
        dropBefore = insertion(at: gesture.location.y).before
      }
      .onEnded { gesture in
        defer { dropBefore = nil }
        guard let start = order.firstIndex(of: id) else { return }
        let target = insertion(at: gesture.location.y).offset
        move(IndexSet(integer: start), target)
      }
  }

  private func insertion(at y: CGFloat) -> (before: Int, offset: Int) {
    let visible = order.enumerated().filter { rowCenters[$0.element] != nil }
    if let next = visible.first(where: { rowCenters[$0.element, default: 0] > y }) {
      return (next.element, next.offset)
    }
    let offset = visible.last.map { $0.offset + 1 } ?? order.count
    return (offset < order.count ? order[offset] : -1, offset)
  }

  private func canShift(_ distance: Int) -> Bool {
    guard !applying, let selection, let position = order.firstIndex(of: selection) else {
      return false
    }
    return order.indices.contains(position + distance)
  }

  private func shift(_ id: Int, by distance: Int) {
    guard let position = order.firstIndex(of: id), order.indices.contains(position + distance)
    else { return }
    move(IndexSet(integer: position), position + (distance > 0 ? 2 : -1))
  }

  private func move(_ indices: IndexSet, _ destination: Int) {
    guard !applying, let first = indices.first else { return }
    let moved = order[first]
    dropBefore = nil
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
      order.move(fromOffsets: indices, toOffset: destination)
      selection = moved
    }
    message = nil
  }

  private func apply() {
    guard let model, !applying else { return }
    applying = true
    let ids = order.map(UInt32.init)
    applyTask = Task {
      let result = await model.reorderedText(order: ids, original: original)
      guard !Task.isCancelled else { return }
      applying = false
      guard case .success(let text) = result else {
        if case .failure(let error) = result { message = error.localizedDescription }
        return
      }
      guard
        session.applyArrangement(
          note: note, expected: original, replacement: text, undo: documentUndo)
      else {
        message = "The page changed while you were arranging it. Cancel and reopen Arrange blocks."
        return
      }
      dismiss()
    }
  }
}

extension PageBlockKind {
  var label: String {
    switch self {
    case .heading: "Heading"
    case .paragraph: "Paragraph"
    case .checklist: "Checklist"
    case .list: "List"
    case .quote: "Quote"
    case .code: "Code"
    case .table: "Table"
    case .divider: "Divider"
    case .other: "Markdown"
    }
  }

  var symbol: String {
    switch self {
    case .heading: "textformat.size"
    case .paragraph: "text.alignleft"
    case .checklist: "checklist"
    case .list: "list.bullet"
    case .quote: "text.quote"
    case .code: "chevron.left.forwardslash.chevron.right"
    case .table: "tablecells"
    case .divider: "minus"
    case .other: "doc.text"
    }
  }
}

extension PageBlockSummary {
  var displayTitle: String {
    if kind == .checklist, let task = preview.firstMatch(of: /^[-+*]\s+\[[ xX]\]\s+(.+)$/) {
      return String(task.output.1)
    }
    if kind == .heading {
      let text = preview.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
      if !text.isEmpty { return text }
    }
    return preview.isEmpty ? kind.label : preview
  }
}

private struct RowCenters: PreferenceKey {
  static let defaultValue: [Int: CGFloat] = [:]
  static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}

enum BlockMoveError: LocalizedError {
  case syntax, metadata

  var errorDescription: String? {
    switch self {
    case .syntax: "This order would change how Markdown reads a block. Try a different position."
    case .metadata: "This move would change the page metadata. Try a different position."
    }
  }
}

extension PageArrangement {
  func reorderedText(order: [UInt32], original: String) async -> Result<String, BlockMoveError> {
    await Task.detached(priority: .userInitiated) {
      guard let text = self.applying(order: order) else { return .failure(.syntax) }
      // The Swift reader also accepts older, indented metadata delimiters.
      let before = original.utf8.dropLast(NoteFiles.body(original).utf8.count)
      let after = text.utf8.dropLast(NoteFiles.body(text).utf8.count)
      guard before.elementsEqual(after) else { return .failure(.metadata) }
      return .success(text)
    }.value
  }
}
