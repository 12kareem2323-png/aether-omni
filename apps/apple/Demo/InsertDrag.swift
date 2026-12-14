import Combine
import SwiftUI

/// Only the two overlays observe the moving pointer. Avoid re-laying out the
/// editor on every event and keep this operation local to the current window.
@MainActor final class InsertDrag: ObservableObject {
  struct Pointer {
    let kind: BlockKind
    let location: CGPoint
  }
  @Published private(set) var pointer: Pointer?
  let drops = PassthroughSubject<Pointer, Never>()
  func track(_ kind: BlockKind, at point: CGPoint) { pointer = Pointer(kind: kind, location: point) }
  func finish(_ kind: BlockKind, at point: CGPoint) {
    guard pointer?.kind == kind else { return }
    pointer = nil
    drops.send(Pointer(kind: kind, location: point))
  }
  func cancel() { if pointer != nil { pointer = nil } }
}

struct InsertGesture: ViewModifier {
  let drag: InsertDrag
  let kind: BlockKind
  let enabled: Bool
  @GestureState private var moving = false
  func body(content: Content) -> some View {
    content.simultaneousGesture(
      DragGesture(minimumDistance: 5, coordinateSpace: .global)
        .updating($moving) { _, state, _ in state = true }
        .onChanged { if enabled { drag.track(kind, at: $0.location) } }
        .onEnded { drag.finish(kind, at: $0.location) }
    )
    .onChange(of: moving) { _, active in
      if !active, drag.pointer?.kind == kind { drag.cancel() }
    }
    .onDisappear { if drag.pointer?.kind == kind { drag.cancel() } }
  }
}

struct InsertDragPreview: View {
  @ObservedObject var drag: InsertDrag
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    GeometryReader { area in
      if let pointer = drag.pointer {
        let rect = area.frame(in: .global)
        let look = StudioLook(preset: theme)
        Label(pointer.kind.rawValue, systemImage: look.icon(pointer.kind.symbol))
          .font(.system(.callout, design: look.design, weight: .semibold))
          .padding(.horizontal, 12).padding(.vertical, 8).fixedSize()
          .foregroundStyle(look.ink).background(look.paper, in: Capsule())
          .overlay { Capsule().strokeBorder(look.accent.opacity(0.55)) }
          .shadow(color: look.accent.opacity(0.18), radius: 7, y: 4)
          .rotationEffect(.degrees(reduced ? 0 : -3))
          .position(x: min(rect.width - 68, max(68, pointer.location.x - rect.minX + 54)),
                    y: min(rect.height - 22, max(22, pointer.location.y - rect.minY - 28)))
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct InsertGuide: View {
  @ObservedObject var drag: InsertDrag
  let frame: CGRect
  let rows: [Int: CGRect]
  let groups: [PageBlockSummary]
  let scroll: (CGFloat) -> Void
  let place: (BlockKind, Int) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  private struct Target {
    let offset: Int
    let rect: CGRect
  }
  private func target(at point: CGPoint) -> Target? {
    guard frame.contains(point) else { return nil }
    let local = point.y - frame.minY
    let nearest = rows.min { abs($0.value.midY - local) < abs($1.value.midY - local) }
    guard let (offset, row) = nearest else { return nil }
    // The last line of the group is also where the Markdown writer puts it.
    let i = groups.partitioningOffset(offset)
    let end = i < groups.count && Int(groups[i].firstLineOffset) <= offset
      ? Int(groups[i].lastLineOffset) : offset
    return Target(offset: end, rect: rows[end] ?? row)
  }
  private var scrollDirection: Int {
    guard let point = drag.pointer?.location, frame.contains(point) else { return 0 }
    if point.y < frame.minY + 26 { return -1 }
    if point.y > frame.maxY - 26 { return 1 }
    return 0
  }
  var body: some View {
    let direction = scrollDirection
    let edge = drag.pointer.flatMap { target(at: $0.location) }
    ZStack(alignment: .topLeading) {
      if let edge {
        Capsule().fill(Color.accentColor).frame(width: edge.rect.width, height: 2)
          .overlay(alignment: .leading) { Circle().fill(Color.accentColor).frame(width: 7, height: 7) }
          .position(x: edge.rect.midX, y: min(frame.height - 4, max(4, edge.rect.maxY + 3)))
          .animation(reduced ? nil : .spring(duration: 0.16, bounce: 0.06), value: edge.offset)
      }
    }
    .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    .allowsHitTesting(false).accessibilityHidden(true)
    .onReceive(drag.drops) { drop in
      if let edge = target(at: drop.location) { place(drop.kind, edge.offset) }
    }
    .task(id: direction) {
      guard direction != 0 else { return }
      while !Task.isCancelled {
        scroll(CGFloat(direction) * 14)
        do { try await Task.sleep(for: .milliseconds(35)) } catch { return }
      }
    }
  }
}

private extension Array where Element == PageBlockSummary {
  func partitioningOffset(_ offset: Int) -> Int {
    var lo = 0, hi = count
    while lo < hi {
      let middle = lo + (hi - lo) / 2
      if Int(self[middle].lastLineOffset) < offset { lo = middle + 1 }
      else { hi = middle }
    }
    return lo
  }
}
