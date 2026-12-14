import SwiftUI

/// One layout per vault snapshot. Resolve Markdown paths once, group connected
/// pages together, and keep the drawing stable when the student changes focus.
struct AtlasLinks: Sendable {
  let pages: [NoteFile]
  var neighbours: [URL: Set<URL>] = [:]
  var positions: [URL: CGPoint] = [:]
  var titles: [URL: String] = [:]
  var paths = Path()
  var dots = Path()
  var edges = 0
  // Inverse viewport lookup keeps pointer tracking independent of vault size.
  private var buckets: [Int: [URL]] = [:]
  private static let step = 32
  private static func bin(_ value: CGFloat) -> Int { Int(min(31, max(0, value * CGFloat(step)))) }
  var orphans: Int { pages.count - neighbours.count }
  private(set) var groups = 0

  init(vault: URL, pages: [NoteFile]) {
    let index = WikiLinkIndex(vault: vault, notes: pages)
    let sorted = pages.sorted { $0.url.path < $1.url.path }
    self.pages = sorted
    for page in sorted {
      if Task.isCancelled { return }
      titles[page.url] = page.title
      for ref in page.wikiLinks {
        guard let other = index.resolve(ref.target, from: page.url), other != page.url else { continue }
        neighbours[page.url, default: []].insert(other)
        neighbours[other, default: []].insert(page.url)
      }
    }
    var ordered: [URL] = []
    var seen = Set<URL>()
    for page in sorted where neighbours[page.url] != nil && !seen.contains(page.url) {
      if Task.isCancelled { return }
      groups += 1
      var cursor = ordered.count
      ordered.append(page.url)
      seen.insert(page.url)
      while cursor < ordered.count {
        let current = ordered[cursor]
        cursor += 1
        for url in (neighbours[current] ?? []).sorted(by: { $0.path < $1.path }) where seen.insert(url).inserted {
          ordered.append(url)
        }
      }
    }
    ordered.append(contentsOf: sorted.map(\.url).filter { !seen.contains($0) })
    guard !ordered.isEmpty else { return }
    // Alternate the direction of each row. Connected pages stay close even
    // when crossing the end of a row. A fixed jitter avoids a rigid lattice.
    let columns = min(ordered.count, Int(ceil(sqrt(Double(ordered.count) * 1.28))))
    let rows = Int(ceil(Double(ordered.count) / Double(columns)))
    for (i, url) in ordered.enumerated() {
      if Task.isCancelled { return }
      let row = i / columns
      let count = min(columns, ordered.count - row * columns)
      let slot = row.isMultiple(of: 2) ? i % columns : count - 1 - i % columns
      let offset = rows == 1 ? 0.0 : sin(Double(i) * 3.7 + 0.1) * 0.13
      let x = (Double(slot) + 0.5 + offset) / Double(count)
      let y = (Double(row) + 0.5 + 0.16 * cos(Double(i) * 2.4 + 0.3)) / Double(rows)
      let point = CGPoint(x: x, y: ordered.count == 1 ? 0.5 : y)
      positions[url] = point
      buckets[Self.bin(point.y) * Self.step + Self.bin(point.x), default: []].append(url)
      let r = min(0.012, 0.19 / sqrt(Double(ordered.count)))
      dots.addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
      for other in neighbours[url] ?? [] where other != url {
        guard let dest = positions[other] else { continue }
        paths.move(to: dest)
        paths.addQuadCurve(to: point, control: CGPoint(x: (dest.x + x) / 2 + (dest.y - point.y) * 0.16,
                                                        y: (dest.y + point.y) / 2 + (point.x - dest.x) * 0.16))
        edges += 1
      }
    }
  }

  func visible(in rect: CGRect, transform: CGAffineTransform, limit: Int = .max) -> [URL] {
    let area = rect.applying(transform.inverted())
    guard area.intersects(CGRect(x: 0, y: 0, width: 1, height: 1)), limit > 0 else { return [] }
    var result = [URL]()
    for y in Self.bin(area.minY)...Self.bin(area.maxY) {
      for x in Self.bin(area.minX)...Self.bin(area.maxX) {
        guard let entries = buckets[y * Self.step + x] else { continue }
        for url in entries {
          guard let pos = positions[url], area.contains(pos) else { continue }
          result.append(url)
          if result.count == limit { return result }
        }
      }
    }
    return result
  }

  func nearest(_ point: CGPoint, transform: CGAffineTransform, distance: CGFloat = 22) -> URL? {
    let box = CGRect(x: point.x - distance, y: point.y - distance, width: 2 * distance, height: 2 * distance)
    var result: URL?
    var best = distance * distance
    for url in visible(in: box, transform: transform) {
      guard let position = positions[url] else { continue }
      let mapped = position.applying(transform)
      let dx = mapped.x - point.x, dy = mapped.y - point.y
      let score = dx * dx + dy * dy
      if score < best { result = url; best = score }
    }
    return result
  }
}

struct AtlasMarker: Identifiable {
  let id: URL
  let point: CGPoint
  var box: CGRect?

  /// Give each label four anchors. A fixed choice per geometry avoids swapping
  /// label positions during hover. Never cover another label or dot.
  static func place(_ point: CGPoint, width: CGFloat, in viewport: CGRect, blocked: [CGRect]) -> CGRect? {
    let width = min(max(24, width), viewport.width - 6)
    guard width > 0 else { return nil }
    let x = max(3, min(viewport.width - width - 3, point.x - width / 2))
    let options = [
      CGPoint(x: x, y: point.y + 13), CGPoint(x: x, y: point.y - 33),
      CGPoint(x: point.x + 13, y: point.y - 10), CGPoint(x: point.x - width - 13, y: point.y - 10)
    ]
    for origin in options {
      let frame = CGRect(origin: origin, size: CGSize(width: width, height: 20))
      if viewport.contains(frame), !blocked.contains(where: { $0.intersects(frame.insetBy(dx: -2, dy: -1)) }) {
        return frame
      }
    }
    return nil
  }
}

struct AtlasGraph: View {
  let links: AtlasLinks
  let selected: URL
  let topics: [RelatedPage]
  let saved: Bool
  let look: StudioLook
  let select: (URL) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var zoom: CGFloat = 1
  @State private var center = CGPoint(x: 0.5, y: 0.5)
  @GestureState private var dragging: CGSize = .zero
  @GestureState private var magnification: CGFloat = 1
  @State private var hovered: URL?
  @State private var progress: CGFloat = 1

  private var zoomLimit: CGFloat { min(120, max(12, sqrt(CGFloat(links.pages.count)) / 2)) }
  private func limited(_ amount: CGFloat) -> CGFloat { min(max(amount, 1), zoomLimit) }
  private func shift(to amount: CGFloat) {
    zoom = limited(amount)
    center = zoom <= 1 ? CGPoint(x: 0.5, y: 0.5) : links.positions[selected] ?? center
  }
  private func transform(_ size: CGSize) -> CGAffineTransform {
    let scale = limited(zoom * magnification)
    let width = max(size.width - 30, 20) * scale
    let height = max(size.height - 44, 30) * scale
    let tx = size.width / 2 - center.x * width + (zoom > 1 ? dragging.width : 0)
    let ty = size.height / 2 - 9 - center.y * height + (zoom > 1 ? dragging.height : 0)
    return CGAffineTransform(a: width, b: 0, c: 0, d: height, tx: tx, ty: ty)
  }

  var body: some View {
    VStack(spacing: 2) {
      GeometryReader { proxy in
        let transform = transform(proxy.size)
        let visible = markers(in: proxy.size, transform: transform)
        ZStack(alignment: .topLeading) {
          Canvas { context, size in paint(&context, size, transform, visible) }
            .contentShape(Rectangle())
            .onTapGesture { point in
              if let url = links.nearest(point, transform: transform) { select(url) }
            }
            .accessibilityHidden(true)
          ForEach(visible) { marker in
            if let box = marker.box { caption(marker, box: box) }
          }
        }
          .onContinuousHover { phase in
            switch phase {
            case .active(let point):
              let label = visible.first { $0.box?.contains(point) == true }
              hovered = label?.id ?? links.nearest(point, transform: transform)
            case .ended: hovered = nil
            }
          }
          .gesture(MagnifyGesture().updating($magnification) { value, state, _ in
            state = value.magnification
          }.onEnded { shift(to: zoom * $0.magnification) })
          .simultaneousGesture(DragGesture(minimumDistance: 4).updating($dragging) { value, state, _ in
            state = value.translation
          }.onEnded { value in
            guard zoom > 1 else { return }
            center.x = min(1, max(0, center.x - value.translation.width / transform.a))
            center.y = min(1, max(0, center.y - value.translation.height / transform.d))
          })
          .clipped()
      }.frame(minHeight: 150, idealHeight: 215)
      HStack(spacing: 10) {
        if let hovered, let name = links.titles[hovered] { Text(name).lineLimit(1) }
        else {
          Label(links.edges == 1 ? "1 link" : "\(links.edges) links", systemImage: "link").labelStyle(.titleAndIcon)
          Text("· \(links.orphans) unlinked")
        }
        Spacer(minLength: 0)
        Button("Zoom out", systemImage: "minus.magnifyingglass") { shift(to: zoom / 1.5) }.disabled(zoom == 1)
        Button("Fit map", systemImage: "scope") { shift(to: 1) }.help("Fit all notes")
        Button("Zoom in", systemImage: "plus.magnifyingglass") { shift(to: zoom * 1.5) }.disabled(zoom >= zoomLimit)
      }.font(.caption.weight(.medium)).labelStyle(.iconOnly).buttonStyle(.borderless)
        .foregroundStyle(look.ink.opacity(0.84)).padding(.horizontal, 14).padding(.bottom, 11)
    }
    .background {
      RadialGradient(colors: [look.contrasting.opacity(0.08), .clear],
                     center: .topLeading, startRadius: 4, endRadius: 300)
    }
    .clipShape(RoundedRectangle(cornerRadius: 18))
    .modifier(StudioSurface(radius: 18))
    .task(id: selected) {
      if zoom > 1 { center = links.positions[selected] ?? center }
      if reduced { progress = 1; return }
      progress = 0
      await Task.yield()
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.32)) { progress = 1 }
    }
  }

  // Build the small set of interactive labels separately from the path of
  // every note. A label is a real button with a stable hit area, even when
  // the user moves the pointer from a dot to its text.
  private func markers(in size: CGSize, transform: CGAffineTransform) -> [AtlasMarker] {
    let overflow = links.positions.count > 14
    let priority = [selected] + topics.map(\.id) + (saved ? (links.neighbours[selected] ?? []).sorted { $0.path < $1.path } : [])
    var list = priority
    if let hovered { list.append(hovered) }
    list += links.visible(in: CGRect(origin: .zero, size: size), transform: transform, limit: 48)
    var used = Set<URL>()
    let viewport = CGRect(origin: .zero, size: size)
    var visible: [AtlasMarker] = []
    for id in list where used.insert(id).inserted {
      guard let pos = links.positions[id]?.applying(transform), viewport.contains(pos) else { continue }
      visible.append(AtlasMarker(id: id, point: pos, box: nil))
      if visible.count >= 52 { break }
    }
    let obstacles = visible.map { CGRect(x: $0.point.x - 9, y: $0.point.y - 9, width: 18, height: 18) }
    var labels: [CGRect] = []
    for i in visible.indices {
      let node = visible[i]
      let active = node.id == selected
      guard let name = links.titles[node.id] else { continue }
      let font = NSFont.systemFont(ofSize: active ? 12 : 11, weight: active ? .bold : .medium)
      let width = ceil((String(name.prefix(36)) as NSString).size(withAttributes: [.font: font]).width)
      let cap: CGFloat = active ? 181 : overflow ? 107 : 141
      if let box = AtlasMarker.place(node.point, width: min(cap, width + 19), in: viewport, blocked: obstacles + labels) {
        labels.append(box)
        visible[i].box = box
      }
    }
    return visible
  }

  @ViewBuilder private func caption(_ marker: AtlasMarker, box: CGRect) -> some View {
    let active = marker.id == selected, over = marker.id == hovered
    let name = links.titles[marker.id] ?? ""
    Button {
      select(marker.id)
    } label: {
      Text(verbatim: name).lineLimit(1).truncationMode(.tail)
        .font(.system(size: active ? 12 : 11, weight: active ? .bold : .medium, design: look.design))
        .foregroundStyle(active || over ? look.accent : look.ink)
        .padding(.horizontal, 5).frame(width: box.width, height: box.height)
        .background(look.paper.opacity(0.94), in: Capsule())
        .overlay { Capsule().strokeBorder(look.accent.opacity(active || over ? 0.46 : 0.11)) }
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityLabel(name).help(name)
      .accessibilityAddTraits(active ? .isSelected : [])
      .position(x: box.midX, y: box.midY)
  }

  private func paint(_ ctx: inout GraphicsContext, _ size: CGSize, _ transform: CGAffineTransform, _ visible: [AtlasMarker]) {
    let focus = hovered ?? selected
    let small = links.positions.count <= 14
    let direct = saved ? links.neighbours[focus] ?? [] : []
    let ideas = Set(topics.filter(\.isIdea).map(\.id))
    let accent = look.accent, mint = look.contrasting
    if saved {
      ctx.stroke(links.paths.applying(transform), with: .color(accent.opacity(small ? 0.36 : 0.20)), lineWidth: small ? 1.8 : 0.75)
    }
    if let origin = links.positions[selected]?.applying(transform) {
      for item in topics where !item.isSaved || item.isIdea {
        guard let dest = links.positions[item.id]?.applying(transform) else { continue }
        if item.isSaved && saved { continue }
        var path = Path()
        path.move(to: origin)
        path.addQuadCurve(to: dest, control: CGPoint(x: (origin.x + dest.x) * 0.5 + (dest.y - origin.y) * 0.1,
                                                     y: (origin.y + dest.y) * 0.5 - (dest.x - origin.x) * 0.1))
        ctx.stroke(path.trimmedPath(from: 0, to: progress),
                   with: .color(mint.opacity(item.isIdea ? 0.95 : 0.54)),
                   style: StrokeStyle(lineWidth: item.isIdea ? 2 : 1.15, lineCap: .round, dash: item.isSaved ? [] : [3, 5]))
      }
    }
    if !small { ctx.fill(links.dots.applying(transform), with: .color(accent.opacity(0.45))) }
    for marker in visible {
      let url = marker.id, point = marker.point
      let active = url == selected || url == hovered
      let nodeTint = ideas.contains(url) ? mint : accent
      let radius: CGFloat = active ? 8 : direct.contains(url) ? 6.5 : 5
      let dot = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
      if active {
        ctx.fill(Path(ellipseIn: dot.insetBy(dx: -5, dy: -5)), with: .color(nodeTint.opacity(0.18)))
        ctx.stroke(Path(ellipseIn: dot.insetBy(dx: -4, dy: -4)), with: .color(nodeTint.opacity(0.6)), lineWidth: 1)
      }
      ctx.fill(Path(ellipseIn: dot), with: .color(nodeTint))
      ctx.stroke(Path(ellipseIn: dot), with: .color(look.paper), lineWidth: 1.5)
    }
  }
}
