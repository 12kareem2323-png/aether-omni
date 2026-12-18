import SwiftUI

/// Anchor the existing editor rows without changing their identity or text-field focus.
struct NoteRowAnchors: PreferenceKey {
  static let defaultValue: [Int: Anchor<CGRect>] = [:]
  static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
    value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
  }
}

enum BlockDragAppearance: Equatable {
  case idle
  case carrying(source: ClosedRange<Int>, above: ClosedRange<Int>?, below: ClosedRange<Int>?)
  case landed(ClosedRange<Int>)
}

struct BlockDragRow: ViewModifier {
  let offset: Int
  @Binding var appearance: BlockDragAppearance
  @Environment(\.notebookReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    var dimmed = false
    var landed = false
    var shift: CGFloat = 0
    switch appearance {
    case .idle: break
    case let .carrying(source, above, below):
      dimmed = source.contains(offset)
      if !reduceMotion && !dimmed {
        if above?.contains(offset) == true { shift = -5 }
        if below?.contains(offset) == true { shift = 5 }
      }
    case .landed(let range):
      landed = range.contains(offset)
    }
    // Only move the drawing. The enclosing row remains the ruler for hit testing.
    return ZStack {
      content
        .background {
          RoundedRectangle(cornerRadius: 6)
            .fill(Color.accentColor.opacity(landed ? 0.14 : 0))
            .padding(.horizontal, -4)
        }
        .opacity(dimmed ? 0.48 : 1)
        .offset(y: shift)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.10), value: shift)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: dimmed)
        .animation(reduceMotion ? nil : .easeOut(duration: landed ? 0.08 : 0.28), value: landed)
    }
  }
}

private extension PageBlockSummary {
  var lineOffsets: ClosedRange<Int> { Int(firstLineOffset)...Int(lastLineOffset) }
}

private struct BlockMap {
  let model: PageArrangement
  let source: String
  let revision: UInt64
  let rows: [PageBlockSummary]
  let offsets: [Int]
  let starts: [Int: Int]
  let ends: [Int: Int]

  init(source: String, revision: UInt64, page: PageSnapshot) {
    self.source = source
    self.revision = revision
    let parsed = PageArrangement.forEditor(source: source)
    model = parsed
    let summaries = parsed.summaries()
    rows = summaries
    offsets = page.rows.map(\.id)
    starts = Dictionary(
      uniqueKeysWithValues: summaries.indices.map { (Int(summaries[$0].firstLineOffset), $0) })
    ends = Dictionary(
      uniqueKeysWithValues: summaries.indices.map { (Int(summaries[$0].lastLineOffset), $0) })
  }
}

private struct ScrollLimits: Equatable {
  let y: CGFloat
  let maximum: CGFloat

  init(_ geometry: ScrollGeometry) {
    y = geometry.visibleRect.minY
    maximum = max(0, geometry.contentSize.height - geometry.visibleRect.height)
  }
}

/// Only the auto-scroll timer needs the live y coordinate. Publishing it
/// to the editor for every scroll event invalidates the entire page.
private final class AutoScrollLimits {
  var current: ScrollLimits?
}

struct InlineBlockMoves: ViewModifier {
  @ObservedObject var session: NotesSession
  let note: URL
  @Binding var appearance: BlockDragAppearance
  let viewport: NoteViewport
  let drop: (BlockKind, Int) -> Void
  @Environment(\.undoManager) private var undo
  @State private var map: BlockMap?
  @State private var applying = false
  @State private var applyTask: Task<Void, Never>?
  @State private var position = ScrollPosition(edge: .top)
  @State private var limits = AutoScrollLimits()
  @State private var landing: (revision: UInt64, index: Int)?

  func body(content: Content) -> some View {
    let revision = session.textRevision
    let page = session.pageSnapshot
    // A newly indexed page must redraw its gutter even when its row anchors did not move.
    let indexedPage = map
    content
      .scrollPosition($position)
      .onScrollGeometryChange(for: ScrollLimits.self, of: { ScrollLimits($0) }) { _, new in
        limits.current = new
      }
      .overlayPreferenceValue(NoteRowAnchors.self) { anchors in
        if let map = indexedPage, !applying {
          GeometryReader { geometry in
            let current = map.revision == revision
            let frames = anchors.compactMapValues { anchor -> CGRect? in
              let rect = geometry[anchor]
              return rect.width > 0 ? rect : nil
            }
            Color.clear.allowsHitTesting(false)
              .onChange(of: NoteViewport.range(frames, height: geometry.size.height), initial: true) { _, range in
                viewport.visible = range
              }
            if map.rows.count > 1, current || map.offsets.count == page.rows.count {
              // Keep the dots steady while typing shifts the UTF-16 offsets.
              // Only the new map may handle gestures or accessibility actions.
              let grips = current ? frames : page.framesBeforeEdit(frames, priorOffsets: map.offsets)
              PageMoveGutter(
                map: map, frames: grips, size: geometry.size, appearance: $appearance, scroll: scroll,
                move: { from, to in apply(map, from: from, to: to) }
              ).id(map.revision).allowsHitTesting(current).accessibilityHidden(!current)
            }
            if current {
              InsertGuide(drag: session.insertDrag, frame: geometry.frame(in: .global), rows: frames,
                          groups: map.rows, scroll: scroll) { kind, offset in
                guard session.note == note && session.textRevision == revision else { return }
                drop(kind, offset)
              }
            }
          }
          .clipped()
        }
      }
      .task(id: revision) { await refreshMap(revision) }
      .onDisappear {
        session.insertDrag.cancel()
        applyTask?.cancel()
      }
  }

  @MainActor
  private func refreshMap(_ revision: UInt64) async {
    guard !Task.isCancelled, session.note == note, session.textRevision == revision else { return }
    if appearance != .idle { appearance = .idle }
    let destination = landing.flatMap { $0.revision == revision ? $0.index : nil }
    if landing != nil { landing = nil }
    if map != nil, destination == nil {
      do { try await Task.sleep(for: .milliseconds(145)) } catch { return }
    }
    guard !Task.isCancelled, session.note == note, session.textRevision == revision else { return }
    let source = session.text, page = session.pageSnapshot
    let updated = await Task.detached(priority: .userInitiated) {
      BlockMap(source: source, revision: revision, page: page)
    }.value
    guard !Task.isCancelled, session.note == note, session.textRevision == revision else { return }
    map = updated
    if let destination, updated.rows.indices.contains(destination) {
      let marker = BlockDragAppearance.landed(updated.rows[destination].lineOffsets)
      appearance = marker
      do { try await Task.sleep(for: .milliseconds(530)) } catch { return }
      if appearance == marker { appearance = .idle }
    }
  }

  private func scroll(_ distance: CGFloat) {
    guard let limits = limits.current else { return }
    let next = min(max(limits.y + distance, 0), limits.maximum)
    if abs(next - limits.y) >= 1 { position.scrollTo(y: next) }
  }

  private func apply(_ map: BlockMap, from: Int, to: Int) {
    guard !applying, session.note == note, session.textRevision == map.revision,
      map.rows.indices.contains(from), (0...map.rows.count).contains(to), from != to, from + 1 != to
    else { return }
    var order = map.rows.indices.map(UInt32.init)
    order.move(fromOffsets: IndexSet(integer: from), toOffset: to)
    applying = true
    applyTask = Task {
      let result = await map.model.reorderedText(order: order, original: map.source)
      defer { applying = false }
      guard !Task.isCancelled, session.note == note, session.textRevision == map.revision else {
        return
      }
      switch result {
      case .success(let text):
        if session.applyArrangement(note: note, expected: map.source, replacement: text, undo: undo) {
          landing = (session.textRevision, from < to ? to - 1 : to)
        }
      case .failure(let error):
        session.error = error.localizedDescription
      }
    }
  }
}

private struct PageMoveGutter: View {
  @Environment(\.notebookReduceMotion) private var reduceMotion
  let map: BlockMap
  let frames: [Int: CGRect]
  let size: CGSize
  @Binding var appearance: BlockDragAppearance
  let scroll: (CGFloat) -> Void
  let move: (Int, Int) -> Void

  private struct Grip: Identifiable {
    let id: Int
    let hit: CGRect
  }
  private struct Boundary {
    let slot: Int
    let y: CGFloat
  }
  private let width: CGFloat = 23
  @State private var dragged: Int?
  @State private var previewTasks: [DragCard.TaskLine] = []
  @State private var pointer: CGPoint?
  @State private var hover: Int?
  @GestureState private var tracking = false

  var body: some View {
    let bounds = CGRect(origin: .zero, size: size)
    let column = frames.values.first ?? .zero
    let x = column.minX - width
    var grips: [Grip] {
      frames.compactMap { offset, frame in
        guard let id = map.starts[offset], frame.intersects(bounds) else { return nil }
        let height = min(24, frame.height + 4)
        return Grip(id: id, hit: CGRect(x: x, y: frame.minY - 2, width: width, height: height))
      }.sorted { $0.id < $1.id }
    }
    var boundaries: [Boundary] {
      // The end of one block and the start of the next describe the same slot.
      // Keep a single resting place even across several blank lines.
      var values: [Int: CGFloat] = [:]
      for (offset, frame) in frames {
        if let id = map.starts[offset] {
          let top = frame.minY - 3
          values[id] = values[id].map { ($0 + top) / 2 } ?? top
        }
        if let id = map.ends[offset] {
          let bottom = frame.maxY + 3
          values[id + 1] = values[id + 1].map { ($0 + bottom) / 2 } ?? bottom
        }
      }
      return values.map { Boundary(slot: $0.key, y: $0.value) }.sorted { $0.slot < $1.slot }
    }
    let handles = grips
    // The insertion boundaries are used exclusively while carrying a block.
    let edges = dragged == nil ? [] : boundaries
    let edge = pointer.flatMap { target($0, bounds, edges) }
    let insertion = edge.flatMap { edge -> Boundary? in
      guard let dragged, edge.slot != dragged, edge.slot != dragged + 1 else { return nil }
      return edge
    }
    let feedback = dragged.map { id in
      let slot = insertion?.slot
      let above = slot.flatMap { $0 > 0 ? map.rows[$0 - 1].lineOffsets : nil }
      let below = slot.flatMap { $0 < map.rows.count ? map.rows[$0].lineOffsets : nil }
      return BlockDragAppearance.carrying(source: map.rows[id].lineOffsets, above: above, below: below)
    }
    let direction = edgeDirection(in: bounds)
    return ZStack(alignment: .topLeading) {
      // One vector path for the idle handles. Only the hovered grip needs
      // its own animation. VoiceOver retains an action for every block.
      let highlighted = dragged ?? hover
      Path { path in
        for grip in handles where grip.id != highlighted {
          path.addPath(GripDots.glyph, transform: .init(translationX: grip.hit.midX - 3.5, y: grip.hit.midY - 5.75))
        }
      }
      .fill(Color.secondary.opacity(0.58))
      .accessibilityChildren {
        ZStack(alignment: .topLeading) {
          ForEach(handles) { grip in
            Color.clear.frame(width: width, height: grip.hit.height)
              .position(x: grip.hit.midX, y: grip.hit.midY)
              .accessibilityElement()
              .accessibilityLabel("Move \(map.rows[grip.id].kind.label.lowercased())")
              .accessibilityHint(map.rows[grip.id].displayTitle)
              .accessibilityActions {
                if grip.id > 0 { Button("Move up") { move(grip.id, grip.id - 1) } }
                if grip.id + 1 < map.rows.count { Button("Move down") { move(grip.id, grip.id + 2) } }
              }
          }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
      }
      if let highlighted, let grip = handles.first(where: { $0.id == highlighted }) {
        GripDots().foregroundStyle(Color.accentColor)
          .scaleEffect(reduceMotion ? 1 : 1.16)
          .position(x: grip.hit.midX, y: grip.hit.midY)
          .transition(reduceMotion ? .identity : .opacity.animation(.easeOut(duration: 0.10)))
          .allowsHitTesting(false).accessibilityHidden(true)
      }
      if let insertion {
        Capsule().fill(Color.accentColor).frame(width: column.width, height: 2)
          .overlay(alignment: .leading) { Circle().fill(Color.accentColor).frame(width: 7, height: 7) }
          .position(x: column.midX, y: min(max(insertion.y, 4), size.height - 4))
          .animation(reduceMotion ? nil : .spring(duration: 0.19, bounce: 0.08), value: insertion.slot)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
      if let dragged, let pointer, bounds.contains(pointer), bounds.width >= 96, bounds.height >= 64 {
        dragPreview(map.rows[dragged], at: pointer, in: bounds)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      // A persistent gutter keeps tracking even if the original row scrolls out of the lazy stack.
      Color.clear.frame(width: width, height: size.height)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .named("inlinePage")) { phase in
          if case .active(let point) = phase {
            let next = handles.first { $0.hit.contains(point) }?.id
            if hover != next { hover = next }
          } else {
            hover = nil
          }
        }
        .gesture(
          DragGesture(minimumDistance: 3, coordinateSpace: .named("inlinePage"))
            .updating($tracking) { _, state, _ in state = true }
            .onChanged { value in
              if dragged == nil {
                dragged = handles.first { $0.hit.contains(value.startLocation) }?.id
                if let dragged {
                  previewTasks = DragCard.taskLines(in: map.source, block: map.rows[dragged])
                }
              }
              if dragged != nil { pointer = value.location }
            }
            .onEnded { value in
              if let dragged, let edge = target(value.location, bounds, edges) {
                move(dragged, edge.slot)
              }
              clearDrag()
            }
        )
        .position(x: x + width / 2, y: size.height / 2)
        .accessibilityHidden(true)
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .coordinateSpace(name: "inlinePage")
    .onChange(of: feedback) { _, updated in
      if let updated { appearance = updated }
      else if case .carrying = appearance { appearance = .idle }
    }
    .onChange(of: tracking) { _, active in if !active { clearDrag() } }
    .task(id: direction) {
      guard direction != 0 else { return }
      while !Task.isCancelled {
        scroll(CGFloat(direction) * 14)
        do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
      }
    }
  }

  private func dragPreview(_ block: PageBlockSummary, at point: CGPoint, in bounds: CGRect) -> some View {
    let width = min(264, bounds.width - 16)
    let height: CGFloat = 68
    let left = min(max(8, point.x + 14), bounds.maxX - width - 8)
    // Keep the insertion line visible, including when dragging along the bottom edge.
    let top = point.y + 14 + height <= bounds.maxY - 8
      ? point.y + 14 : max(8, point.y - height - 14)
    return DragCard(block: block, tasks: previewTasks, width: width, height: height)
      .position(x: left + width / 2, y: top + height / 2)
  }

  private func target(_ point: CGPoint, _ bounds: CGRect, _ edges: [Boundary]) -> Boundary? {
    guard bounds.contains(point) else { return nil }
    return edges.min { abs($0.y - point.y) < abs($1.y - point.y) }
  }

  private func edgeDirection(in bounds: CGRect) -> Int {
    guard dragged != nil, let pointer, bounds.contains(pointer) else { return 0 }
    if pointer.y < 30 { return -1 }
    if pointer.y > bounds.height - 30 { return 1 }
    return 0
  }

  private func clearDrag() {
    dragged = nil
    pointer = nil
  }
}

private struct DragCard: View {
  struct TaskLine {
    let title: String
    let checked: Bool
  }

  let block: PageBlockSummary
  let tasks: [TaskLine]
  let width: CGFloat
  let height: CGFloat
  @State private var lifted = false
  @Environment(\.notebookReduceMotion) private var reduceMotion

  static func taskLines(in source: String, block: PageBlockSummary) -> [TaskLine] {
    guard block.kind == .checklist else { return [] }
    let start = String.Index(utf16Offset: Int(block.firstLineOffset), in: source)
    let lines = source[start...].prefix(480).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    return Array(lines.prefix(Int(block.lineCount)).compactMap { line -> TaskLine? in
      guard let task = line.firstMatch(of: /^\s*[-*+]\s+\[([ xX])\]\s+(.+)$/) else { return nil }
      return TaskLine(title: String(task.output.2), checked: task.output.1 != " ")
    }.prefix(2))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 5) {
        Image(systemName: block.kind.symbol).foregroundStyle(.tint)
        Text(block.kind.label)
        if block.lineCount > 1 { Text("· \(block.lineCount) lines") }
      }.font(.caption).foregroundStyle(.secondary)
      if tasks.isEmpty {
        Text(verbatim: block.displayTitle).font(.callout).lineLimit(2)
      } else {
        ForEach(tasks.indices, id: \.self) { index in
          let task = tasks[index]
          HStack(spacing: 6) {
            Image(systemName: task.checked ? "checkmark.square.fill" : "square")
              .foregroundStyle(task.checked ? Color.accentColor : .secondary)
            Text(verbatim: task.title).lineLimit(1)
          }.font(.callout)
        }
      }
    }
    .padding(.horizontal, 12)
    .frame(width: width, height: height, alignment: .leading)
    .workspaceGlass(radius: 12)
    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
    .scaleEffect(reduceMotion || lifted ? 1 : 0.94, anchor: .leading)
    .onAppear {
      withAnimation(reduceMotion ? nil : .spring(duration: 0.19, bounce: 0.11)) { lifted = true }
    }
  }
}

private struct GripDots: View {
  static let glyph = Path { path in
    for row in 0..<3 {
      for column in 0..<2 {
        path.addEllipse(in: CGRect(x: CGFloat(column) * 4.5, y: CGFloat(row) * 4.5, width: 2.5, height: 2.5))
      }
    }
  }

  var body: some View { Self.glyph.fill(.foreground).frame(width: 7, height: 11.5) }
}
