import SwiftUI

/// One layout per vault snapshot. Resolve Markdown paths once, group connected
/// pages together, and keep the drawing stable when the student changes focus.
struct AtlasLinks: Sendable {
  let pages: [NoteFile]
  var neighbours: [URL: Set<URL>] = [:]
  var positions: [URL: CGPoint] = [:]
  var titles: [URL: String] = [:]
  var paths = Path()
  var dots = [Path](repeating: Path(), count: 6)
  var folderGroup = [URL:Int]()
  var hubs = [URL]()
  let arrangement: AtlasArrangement
  var groupCount: Int { Set(folderGroup.values).count }
  var edges = 0
  // Inverse viewport lookup keeps pointer tracking independent of vault size.
  private var buckets: [Int: [URL]] = [:]
  private static let step = 32
  private static func bin(_ value: CGFloat) -> Int { Int(min(31, max(0, value * CGFloat(step)))) }
  var orphans: Int { pages.count - neighbours.count }
  private(set) var groups = 0

  init(vault: URL, pages: [NoteFile], arrangement: AtlasArrangement = .network) {
    let index = WikiLinkIndex(vault: vault, notes: pages)
    var adjacent = [URL:Set<URL>]()
    for page in pages {
      if Task.isCancelled { break }
      for ref in page.wikiLinks {
        guard let other = index.resolve(ref.target, from: page.url), other != page.url else { continue }
        adjacent[page.url, default: []].insert(other)
        adjacent[other, default: []].insert(page.url)
      }
    }
    self.init(pages: pages, adjacent: adjacent, arrangement: arrangement)
  }

  /// Keep the original vault resolution. A previously ambiguous [[Title]]
  /// must never become an edge because another Title was filtered out.
  func neighbourhood(of url: URL, depth: AtlasDepth, topics: [URL] = [], saved: Bool = true) -> Self {
    guard depth != .all, positions[url] != nil else { return self }
    var subset = Set(topics.filter { positions[$0] != nil })
    if saved { subset.formUnion(neighbours[url] ?? []) }
    if saved && depth.distance == 2 {
      let first = subset
      for target in first { subset.formUnion(neighbours[target] ?? []) }
    }
    subset.insert(url)
    var filtered = [URL:Set<URL>]()
    if saved {
      for member in subset {
        if Task.isCancelled { return self }
        if let linked = neighbours[member]?.intersection(subset), !linked.isEmpty { filtered[member] = linked }
      }
    }
    var result = Self(pages: pages.filter { subset.contains($0.url) }, adjacent: filtered, arrangement: arrangement)
    result.folderGroup = folderGroup.filter { subset.contains($0.key) }
    result.drawPaths()
    return result
  }

  private init(pages: [NoteFile], adjacent: [URL:Set<URL>], arrangement: AtlasArrangement) {
    self.arrangement = arrangement
    let sorted = pages.sorted { $0.url.path < $1.url.path }
    self.pages = sorted
    neighbours = adjacent
    var folders = [String:Int]()
    for page in sorted {
      let folder = page.url.deletingLastPathComponent().path
      if folders[folder] == nil { folders[folder] = folders.count % 6 }
      folderGroup[page.url] = folders[folder]
      titles[page.url] = page.title
    }
    func stronger(_ a: URL, _ b: URL) -> Bool {
      let d = adjacent[a]?.count ?? 0, e = adjacent[b]?.count ?? 0
      return d == e ? a.path < b.path : d > e
    }
    let ranked = adjacent.keys.sorted(by: stronger)
    hubs = Array(ranked.prefix(24))
    var ordered = [URL](), components = [Range<Int>]()
    var seen = Set<URL>()
    for root in ranked where seen.insert(root).inserted {
      if Task.isCancelled { return }
      let offset = ordered.count
      var cursor = offset
      ordered.append(root)
      while cursor < ordered.count {
        let current = ordered[cursor]
        cursor += 1
        for url in (adjacent[current] ?? []).sorted(by: stronger) where seen.insert(url).inserted {
          ordered.append(url)
        }
      }
      components.append(offset..<ordered.count)
    }
    groups = components.count
    ordered.append(contentsOf: sorted.map(\.url).filter { !seen.contains($0) })
    let indices = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($1, $0) })
    var springs = [AtlasLayout.Edge]()
    for (i, url) in ordered.enumerated() {
      guard let others = adjacent[url] else { continue }
      let targets = others.compactMap { indices[$0] }.filter { $0 > i }.sorted()
      springs.append(contentsOf: targets.map { AtlasLayout.Edge(a: i, b: $0) })
    }
    let points = AtlasLayout.place(count: ordered.count, components: components, edges: springs, shape: arrangement)
    for (url, point) in zip(ordered, points) {
      positions[url] = point
      buckets[Self.bin(point.y) * Self.step + Self.bin(point.x), default: []].append(url)
    }
    drawPaths()
  }

  private mutating func drawPaths() {
    dots = [Path](repeating: Path(), count: 6)
    paths = Path(); edges = 0
    let baseRadius = min(0.0075, 0.17 / sqrt(Double(max(1, pages.count))))
    for page in pages {
      if Task.isCancelled { return }
      let url = page.url
      guard let point = positions[url] else { continue }
      let r = baseRadius * min(2.2, 1 + 0.19 * sqrt(Double(neighbours[url]?.count ?? 0)))
      dots[folderGroup[url] ?? 0].addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
      for other in neighbours[url] ?? [] where other.path < url.path {
        guard let dest = positions[other] else { continue }
        paths.move(to: dest)
        paths.addLine(to: point)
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
  let showLabels: Bool
  let colorFolders: Bool
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var zoom: CGFloat = 1
  @State private var center = CGPoint(x: 0.5, y: 0.5)
  @GestureState private var dragging = Motion()
  @GestureState private var magnification: CGFloat = 1
  @State private var hovered: URL?
  @State private var start: Date?
  @State private var moved: [URL:CGPoint] = [:]

  private struct Motion {
    var active = false
    var node: URL?
    var translation: CGSize = .zero
  }

  private var zoomLimit: CGFloat { min(120, max(12, sqrt(CGFloat(links.pages.count)) / 2)) }
  private var allowsDragging: Bool { links.pages.count <= 512 && links.edges <= 3500 }
  private func limited(_ amount: CGFloat) -> CGFloat { min(max(amount, 1), zoomLimit) }
  private func shift(to amount: CGFloat, recenter: Bool = true) {
    zoom = limited(amount)
    if zoom <= 1 { center = CGPoint(x: 0.5, y: 0.5) }
    else if recenter { center = position(selected) ?? center }
  }
  private func transform(_ size: CGSize) -> CGAffineTransform {
    let scale = limited(zoom * magnification)
    let height = max(size.height - 28, 30) * scale
    let available = max(size.width - 44, 20) * scale
    let width = links.arrangement == .brain ? min(height * 1.55, available) : available
    let offset = dragging.node == nil && zoom > 1 ? dragging.translation : .zero
    return CGAffineTransform(a: width, b: 0, c: 0, d: height,
      tx: size.width / 2 - center.x * width + offset.width, ty: size.height / 2 - center.y * height + offset.height)
  }
  private func position(_ url: URL) -> CGPoint? { moved[url] ?? links.positions[url] }
  private func shifted(_ base: CGPoint, _ translation: CGSize, in transform: CGAffineTransform) -> CGPoint {
    CGPoint(x: min(0.98, max(0.02, base.x + translation.width / transform.a)),
            y: min(0.98, max(0.02, base.y + translation.height / transform.d)))
  }
  private func point(_ url: URL, _ transform: CGAffineTransform) -> CGPoint? {
    guard var p = position(url) else { return nil }
    if dragging.node == url { p = shifted(p, dragging.translation, in: transform) }
    return p.applying(transform)
  }
  private func hit(_ point: CGPoint, in transform: CGAffineTransform) -> URL? {
    if moved.isEmpty { return links.nearest(point, transform: transform, distance: 15) }
    var distance: CGFloat = 15 * 15
    var best: URL?
    for id in links.positions.keys {
      guard let mapped = position(id)?.applying(transform) else { continue }
      let dx = mapped.x - point.x, dy = mapped.y - point.y
      if dx * dx + dy * dy < distance { best = id; distance = dx * dx + dy * dy }
    }
    return best
  }

  var body: some View {
    VStack(spacing: 2) {
      GeometryReader { proxy in
        let transform = transform(proxy.size)
        let visible = markers(in: proxy.size, transform: transform)
        ZStack(alignment: .topLeading) {
          TimelineView(.animation(minimumInterval: 1.0 / 60, paused: start == nil || reduced)) { timeline in
            let progress = start.map { min(1, max(0, timeline.date.timeIntervalSince($0) / 0.54)) } ?? 1
            Canvas { context, size in
              paint(&context, size, transform, visible, reduced ? 1 : CGFloat(progress))
            }
          }
          .contentShape(Rectangle())
          .onTapGesture { location in
            if let url = hit(location, in: transform) { select(url) }
          }
          .accessibilityHidden(true)
          if showLabels {
            ForEach(visible) { marker in
              if let box = marker.box { caption(marker, box: box) }
            }
          }
        }
        .onContinuousHover { phase in
          if dragging.active { return }
          switch phase {
          case .active(let point):
            let label = showLabels ? visible.first { $0.box?.contains(point) == true } : nil
            let candidate = label?.id ?? hit(point, in: transform)
            if hovered != candidate { hovered = candidate }
          case .ended: hovered = nil
          }
        }
        .gesture(MagnifyGesture().updating($magnification) { value, state, _ in
          state = value.magnification
        }.onEnded { shift(to: zoom * $0.magnification, recenter: false) })
        .simultaneousGesture(DragGesture(minimumDistance: 4).updating($dragging) { value, state, _ in
          if !state.active {
            state.active = true
            if allowsDragging { state.node = hit(value.startLocation, in: transform) }
          }
          state.translation = value.translation
        }.onEnded { value in
          if allowsDragging, let id = dragging.node ?? hit(value.startLocation, in: transform), let base = position(id) {
            moved[id] = shifted(base, value.translation, in: transform)
            hovered = nil
          } else if zoom > 1 {
            center.x = min(1, max(0, center.x - value.translation.width / transform.a))
            center.y = min(1, max(0, center.y - value.translation.height / transform.d))
          }
        })
        .clipped()
      }.frame(minHeight: 150, idealHeight: 290)
      HStack(spacing: 10) {
        if let hovered, let name = links.titles[hovered] { Text(verbatim: name).lineLimit(1) }
        else {
          Text("\(links.pages.count) notes  ·  \(links.edges) links").monospacedDigit()
          if links.orphans > 0 { Text("·  \(links.orphans) unlinked").lineLimit(1) }
        }
        Spacer(minLength: 0)
        if !moved.isEmpty {
          Button("Reset positions", systemImage: "arrow.counterclockwise") { moved.removeAll() }.help("Reset moved dots")
        }
        Button("Zoom out", systemImage: "minus.magnifyingglass") { shift(to: zoom / 1.5) }.disabled(zoom == 1)
        Button("Fit map", systemImage: "scope") { shift(to: 1) }.help("Fit all notes")
        Button("Zoom in", systemImage: "plus.magnifyingglass") { shift(to: zoom * 1.5) }.disabled(zoom >= zoomLimit)
      }.font(.caption.weight(.medium)).labelStyle(.iconOnly).buttonStyle(.borderless)
        .foregroundStyle(look.ink.opacity(0.84)).padding(.horizontal, 14).padding(.bottom, 11)
    }
    .background {
      RadialGradient(colors: [look.contrasting.opacity(0.09), .clear],
                     center: .topLeading, startRadius: 4, endRadius: 300)
    }
    .clipShape(look.tile(20))
    .modifier(StudioSurface(radius: 20))
    .task(id: selected) {
      if zoom > 1 { center = position(selected) ?? center }
      guard !reduced, links.pages.count < 1800 else { start = nil; return }
      start = .now
      do { try await Task.sleep(for: .milliseconds(570)) } catch { return }
      start = nil
    }
  }

  // Build the small set of interactive labels separately from the path of
  // every note. A label is a real button with a stable hit area, even when
  // the user moves the pointer from a dot to its text.
  private func markers(in size: CGSize, transform: CGAffineTransform) -> [AtlasMarker] {
    let overflow = links.positions.count > 14
    var list = [selected] + topics.map(\.id)
    if let id = dragging.node { list.insert(id, at: 0) }
    if let hovered { list.insert(hovered, at: 1) }
    if saved, let direct = links.neighbours[selected], direct.count < 150 {
      list += direct.sorted { $0.path < $1.path }
    }
    list += links.hubs
    list += moved.keys.sorted(by: { $0.path < $1.path })
    list += links.visible(in: CGRect(origin: .zero, size: size), transform: transform, limit: 64)
    var used = Set<URL>()
    let viewport = CGRect(origin: .zero, size: size)
    var visible: [AtlasMarker] = []
    for id in list where used.insert(id).inserted {
      guard let pos = point(id, transform), viewport.contains(pos) else { continue }
      visible.append(AtlasMarker(id: id, point: pos, box: nil))
      if visible.count >= 52 { break }
    }
    if !showLabels { return visible }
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
      .opacity(isDimmed(marker.id) ? 0.46 : 1)
      .animation(reduced ? nil : .easeOut(duration: 0.14), value: isDimmed(marker.id))
      .accessibilityLabel(name).help(name)
      .accessibilityAddTraits(active ? .isSelected : [])
      .position(x: box.midX, y: box.midY)
  }

  private func isDimmed(_ url: URL) -> Bool {
    guard let focus = dragging.node ?? hovered, url != focus && url != selected else { return false }
    if saved && links.neighbours[focus]?.contains(url) == true { return false }
    return focus != selected || !topics.contains { $0.id == url }
  }

  private func paint(_ ctx: inout GraphicsContext, _ size: CGSize, _ transform: CGAffineTransform,
                     _ visible: [AtlasMarker], _ progress: CGFloat) {
    let focus = dragging.node ?? hovered ?? selected
    let small = links.positions.count <= 38
    let direct = saved ? links.neighbours[focus] ?? [] : []
    let ideas = Set(topics.filter(\.isIdea).map(\.id))
    let palette = AtlasInk.palette(look)
    let accent = look.accent, mint = look.contrasting
    let relocating = !moved.isEmpty || dragging.node != nil
    let reveal = 1 - pow(1 - progress, 3)

    if links.arrangement == .brain { AtlasInk.brain(in: &ctx, transform: transform, look: look) }

    if saved {
      var wires = Path()
      if relocating {
        for (page, neighbours) in links.neighbours {
          guard let origin = point(page, transform) else { continue }
          for target in neighbours where page.path < target.path {
            guard let dest = point(target, transform) else { continue }
            wires.move(to: origin)
            wires.addLine(to: dest)
          }
        }
      } else { wires = links.paths.applying(transform) }
      ctx.stroke(wires, with: .color(look.ink.opacity(hovered != nil ? 0.09 : small ? 0.25 : 0.15)),
                 lineWidth: small ? 1.35 : 0.7)
      if let origin = point(focus, transform) {
        var active = Path()
        for url in direct.prefix(750) {
          guard let dest = point(url, transform) else { continue }
          active.move(to: origin)
          active.addLine(to: CGPoint(x: origin.x + (dest.x - origin.x) * reveal,
                                     y: origin.y + (dest.y - origin.y) * reveal))
        }
        ctx.stroke(active, with: .color(accent.opacity(0.77)), style: StrokeStyle(lineWidth: small ? 2.0 : 1.1, lineCap: .round))
      }
    }
    if let origin = point(selected, transform) {
      for item in topics where !item.isSaved {
        guard let dest = point(item.id, transform) else { continue }
        var path = Path()
        path.move(to: origin)
        path.addQuadCurve(to: dest, control: CGPoint(x: (origin.x + dest.x) * 0.5 + (dest.y - origin.y) * 0.1,
                                                     y: (origin.y + dest.y) * 0.5 - (dest.x - origin.x) * 0.1))
        ctx.stroke(path.trimmedPath(from: 0, to: reveal),
                   with: .color(mint.opacity(item.isIdea ? 0.95 : 0.65)),
                   style: StrokeStyle(lineWidth: item.isIdea ? 2.0 : 1.5, lineCap: .round, dash: [3, 5]))
      }
    }
    if !small && !relocating {
      for (index, dots) in links.dots.enumerated() where !dots.isEmpty {
        let tint = colorFolders ? palette[index] : accent
        ctx.fill(dots.applying(transform), with: .color(tint.opacity(hovered == nil ? 0.69 : 0.23)))
      }
    } else if relocating && !small {
      for id in links.positions.keys {
        guard let p = point(id, transform) else { continue }
        let tint = colorFolders ? palette[links.folderGroup[id] ?? 0] : accent
        ctx.fill(Path(ellipseIn: CGRect(x: p.x-3, y: p.y-3, width: 6, height: 6)), with: .color(tint.opacity(0.68)))
      }
    }
    for marker in visible.reversed() {
      let url = marker.id, p = marker.point
      let active = url == selected || url == focus
      let color = colorFolders ? palette[links.folderGroup[url] ?? 0] : accent
      let tint = !colorFolders && ideas.contains(url) ? mint : color
      let degree = CGFloat(links.neighbours[url]?.count ?? 0)
      let scale = min(5, degree.squareRoot() * 1.45)
      let radius = (active ? 8 : direct.contains(url) ? 5.75 : small ? 4.5 : 2.7) + scale
      let dot = CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius)
      if active {
        ctx.fill(Path(ellipseIn: dot.insetBy(dx: -6, dy: -6)), with: .color(tint.opacity(0.15)))
        ctx.stroke(Path(ellipseIn: dot.insetBy(dx: -4, dy: -4)), with: .color(tint.opacity(0.7)), lineWidth: 1.2)
        if progress < 1 && url == selected {
          AtlasInk.pulse(&ctx, at: p, tint: tint, progress: progress, radius: radius)
        }
      }
      ctx.fill(Path(ellipseIn: dot), with: .color(look.paper))
      ctx.fill(Path(ellipseIn: dot), with: .color(tint.opacity(isDimmed(url) ? 0.29 : 1)))
      ctx.stroke(Path(ellipseIn: dot), with: .color(look.paper), lineWidth: 1.45)
      if url == selected {
        ctx.fill(Path(ellipseIn: CGRect(x: p.x-2.6, y: p.y-2.6, width: 5.2, height: 5.2)), with: .color(look.paper))
      }
    }
  }
}
