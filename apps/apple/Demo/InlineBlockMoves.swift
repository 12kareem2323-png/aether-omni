import SwiftUI

/// Anchor the existing editor rows without changing their identity or text-field focus.
struct NoteRowAnchors: PreferenceKey {
  static let defaultValue: [Int: Anchor<CGRect>] = [:]
  static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
    value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
  }
}

private struct BlockMap {
  let model: PageArrangement
  let source: String
  let revision: UInt64
  let rows: [PageBlockSummary]
  let starts: [Int: Int]
  let ends: [Int: Int]

  init(source: String, revision: UInt64) {
    self.source = source
    self.revision = revision
    let parsed = PageArrangement(source: source)
    model = parsed
    let summaries = parsed.summaries()
    rows = summaries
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

struct InlineBlockMoves: ViewModifier {
  @ObservedObject var session: NotesSession
  let note: URL
  @Environment(\.undoManager) private var undo
  @State private var map: BlockMap?
  @State private var applying = false
  @State private var applyTask: Task<Void, Never>?
  @State private var position = ScrollPosition(edge: .top)
  @State private var limits: ScrollLimits?

  func body(content: Content) -> some View {
    let revision = session.textRevision
    content
      .scrollPosition($position)
      .onScrollGeometryChange(for: ScrollLimits.self, of: { ScrollLimits($0) }) { _, new in
        limits = new
      }
      .overlayPreferenceValue(NoteRowAnchors.self) { anchors in
        if let map, map.revision == revision, map.rows.count > 1, !applying {
          GeometryReader { geometry in
            let frames = anchors.compactMapValues { anchor -> CGRect? in
              let rect = geometry[anchor]
              return rect.width > 0 ? rect : nil
            }
            PageMoveGutter(
              map: map, frames: frames, size: geometry.size, scroll: scroll,
              move: { from, to in
                apply(map, from: from, to: to)
              }
            )
            .id(revision)
          }
          .clipped()
        }
      }
      .task(id: revision) {
        // Coalesce keystrokes while a block is being typed. A stale layout is never interactive.
        if map != nil {
          do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
        }
        let text = session.text
        let updated = await Task.detached(priority: .userInitiated) {
          BlockMap(source: text, revision: revision)
        }.value
        guard !Task.isCancelled, session.note == note, session.textRevision == revision else {
          return
        }
        map = updated
      }
      .onDisappear { applyTask?.cancel() }
  }

  private func scroll(_ distance: CGFloat) {
    guard let limits else { return }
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
        session.applyArrangement(note: note, expected: map.source, replacement: text, undo: undo)
      case .failure(let error):
        session.error = error.localizedDescription
      }
    }
  }
}

private struct PageMoveGutter: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let map: BlockMap
  let frames: [Int: CGRect]
  let size: CGSize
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
      var values: [Boundary] = []
      for (offset, frame) in frames {
        if let id = map.starts[offset] { values.append(Boundary(slot: id, y: frame.minY - 3)) }
        if let id = map.ends[offset] { values.append(Boundary(slot: id + 1, y: frame.maxY + 3)) }
      }
      return values.sorted { $0.y < $1.y }
    }
    let handles = grips
    let edges = boundaries
    let direction = edgeDirection(in: bounds)
    return ZStack(alignment: .topLeading) {
      ForEach(handles) { grip in
        GripDots()
          .scaleEffect(!reduceMotion && hover == grip.id ? 1.18 : 1)
          .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: hover == grip.id)
          .foregroundStyle(
            hover == grip.id || dragged == grip.id
              ? Color.accentColor : Color.secondary.opacity(0.58)
          )
          .frame(width: width, height: grip.hit.height)
          .position(x: grip.hit.midX, y: grip.hit.midY)
          .accessibilityElement()
          .accessibilityLabel("Move \(map.rows[grip.id].kind.label.lowercased())")
          .accessibilityHint(map.rows[grip.id].displayTitle)
          .accessibilityActions {
            if grip.id > 0 { Button("Move up") { move(grip.id, grip.id - 1) } }
            if grip.id + 1 < map.rows.count { Button("Move down") { move(grip.id, grip.id + 2) } }
          }
      }
      if let dragged, let pointer, let edge = target(pointer, bounds, edges),
        edge.slot != dragged, edge.slot != dragged + 1
      {
        Capsule().fill(Color.accentColor).frame(width: column.width, height: 2)
          .position(x: column.midX, y: min(max(edge.y, 1), size.height - 1))
          .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: edge.slot)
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
            hover = handles.first { $0.hit.contains(point) }?.id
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
    let width = min(224, bounds.width - 16)
    let height: CGFloat = 48
    let left = min(max(8, point.x + 14), bounds.maxX - width - 8)
    // Keep the insertion line visible, including when dragging along the bottom edge.
    let top = point.y + 14 + height <= bounds.maxY - 8
      ? point.y + 14 : max(8, point.y - height - 14)
    return HStack(spacing: 8) {
      Image(systemName: block.kind.symbol).foregroundStyle(Color.accentColor)
      VStack(alignment: .leading, spacing: 1) {
        Text(block.kind.label).font(.caption).foregroundStyle(.secondary)
        Text(verbatim: block.displayTitle).font(.callout).lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 10)
    .frame(width: width, height: height)
    .workspaceGlass(radius: 11)
    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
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

private struct GripDots: View {
  var body: some View {
    Canvas { context, size in
      for row in 0..<3 {
        for column in 0..<2 {
          let x = size.width / 2 + CGFloat(column) * 4.5 - 3.5
          let y = size.height / 2 + CGFloat(row) * 4.5 - 5.75
          context.fill(
            Path(ellipseIn: CGRect(x: x, y: y, width: 2.5, height: 2.5)), with: .foreground)
        }
      }
    }
  }
}
