import SwiftUI

private struct AtlasLinks: Sendable {
  var neighbours: [URL: Set<URL>] = [:]
  var positions: [URL: CGPoint] = [:]
  var paths = Path()
  var dots = Path()
  init(vault: URL, pages: [NoteFile]) {
    // A normalized drawing is built once per catalog revision. All notes,
    // including isolated ones, have a point that can be selected.
    let sorted = pages.sorted { $0.url.path < $1.url.path }
    for (i, page) in sorted.enumerated() {
      let theta = Double(i) * 2.3999632297
      let radius = sqrt((Double(i) + 0.5) / Double(sorted.count)) * 0.46
      let point = CGPoint(x: 0.5 + cos(theta) * radius, y: 0.5 + sin(theta) * radius)
      positions[page.url] = point
      let r = min(0.016, 0.35 / sqrt(Double(sorted.count)))
      dots.addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2*r, height: 2*r))
    }
    let resolver = WikiLinkIndex(vault: vault, notes: pages)
    for page in pages {
      if Task.isCancelled { return }
      for link in page.wikiLinks {
        guard let url = resolver.resolve(link.target, from: page.url), url != page.url else { continue }
        if neighbours[page.url]?.contains(url) != true, let from = positions[page.url], let to = positions[url] {
          paths.move(to: from); paths.addLine(to: to)
        }
        neighbours[page.url, default: []].insert(url)
        neighbours[url, default: []].insert(page.url)
      }
    }
  }
}

struct VaultAtlas: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  @State private var selected: URL?
  @State private var links: AtlasLinks?
  @State private var showLinks = true
  @State private var showTopics = true
  @State private var showTheme = true
  @State private var proposed: NoteTheme?
  @State private var generation: Task<Void, Never>?
  @State private var themeStatus = ""

  private var page: NoteFile? {
    (selected ?? session.note).flatMap(session.indexedNote) ?? session.catalog.notes.first
  }
  private var visiblePages: [NoteFile] {
    query.isEmpty ? session.catalog.notes : session.catalog.notes.filter {
      $0.title.localizedCaseInsensitiveContains(query) || session.relativePath($0).localizedCaseInsensitiveContains(query)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Vault Map", systemImage: VaultTool.atlas.symbol).font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack(spacing: 14) {
        Toggle("My links", isOn: $showLinks)
        Toggle("Topic matches", isOn: $showTopics)
        Toggle("Theme agent", isOn: $showTheme)
      }.toggleStyle(.checkbox).tint(session.vaultStyle.effectiveAccent)
      Divider()
      HStack(alignment: .top, spacing: 14) {
        VStack(alignment: .leading) {
          if let links, !links.positions.isEmpty {
            GeometryReader { geo in
              Canvas { ctx, size in
                let transform = CGAffineTransform(scaleX: size.width, y: size.height)
                if showLinks { ctx.stroke(links.paths.applying(transform), with: .color(.secondary.opacity(0.45)), lineWidth: 0.7) }
                ctx.fill(links.dots.applying(transform), with: .color(session.vaultStyle.effectiveAccent))
                if let page, let pt = links.positions[page.url] {
                  let dot = CGRect(x: pt.x * size.width - 5, y: pt.y * size.height - 5, width: 10, height: 10)
                  ctx.stroke(Path(ellipseIn: dot), with: .color(.primary), lineWidth: 1.6)
                }
              }.contentShape(Rectangle()).onTapGesture { tap in
                let nearest = links.positions.min { a, b in
                  let x = a.value, y = b.value
                  return hypot(x.x * geo.size.width - tap.x, x.y * geo.size.height - tap.y) <
                         hypot(y.x * geo.size.width - tap.x, y.y * geo.size.height - tap.y)
                }
                if let nearest { selected = nearest.key }
              }.accessibilityHidden(true)
            }.frame(height: 105)
          }
          TextField("Find a note", text: $query).textFieldStyle(.roundedBorder)
          Text("\(visiblePages.count) notes").font(.caption).foregroundStyle(.secondary)
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
              ForEach(visiblePages) { item in
                Button { selected = item.url } label: {
                  VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).fontWeight(.medium).lineLimit(1)
                    Text(session.relativePath(item)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                  }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(item.url == page?.url ? session.vaultStyle.effectiveAccent.opacity(0.16) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
              }
            }
          }
        }.frame(width: 160)
        Divider()
        if let page {
          ScrollView {
            VStack(alignment: .leading, spacing: 14) {
              Button { session.openLinkedPage(page.url); if session.note == page.url { dismiss() } } label: {
                Label(page.title, systemImage: "arrow.up.right.square").font(.title3.bold())
              }.buttonStyle(.plain).help("Open this note")
              let neighbours = (links?.neighbours[page.url] ?? []).sorted { $0.path < $1.path }
              let topics = session.relatedTopics(for: page.title + " " + page.summary, excluding: page.url)
              diagram(page, linked: showLinks ? neighbours.prefix(3).compactMap(session.indexedNote) : [],
                      topics: showTopics ? Array(topics.prefix(2)) : [])
              if showLinks {
                let urls = links?.neighbours[page.url] ?? []
                branch("My links", symbol: "link", color: session.vaultStyle.effectiveAccent) {
                  if links == nil { ProgressView().controlSize(.small) }
                  else if urls.isEmpty { Text("No incoming or outgoing links").foregroundStyle(.secondary) }
                  else {
                    ForEach(urls.sorted(by: { $0.path < $1.path }), id: \.self) { url in
                      if let target = session.indexedNote(url) { node(target) }
                    }
                  }
                }
              }
              if showTopics {
                let matches = topics
                branch("Topic matches", symbol: "sparkle.magnifyingglass", color: .teal) {
                  if matches.isEmpty { Text("No matching topics yet").foregroundStyle(.secondary) }
                  ForEach(matches) { node($0) }
                }
              }
              if showTheme {
                branch("Theme agent", symbol: "paintpalette", color: .orange) {
                  Text("Vault appearance · " + (session.vaultStyle.theme?.rawValue ?? "Notebook"))
                    .font(.callout)
                  if let preset = proposed {
                    Button("Apply \(preset.emblem ?? "") \(preset.rawValue)") {
                      var style = session.vaultStyle
                      style.choose(preset)
                      session.setVaultStyle(style)
                      proposed = nil
                      themeStatus = "Applied to this vault"
                    }
                  } else {
                    Button("Suggest a theme for this topic") { suggestTheme(for: page) }
                      .disabled(generation != nil)
                  }
                  if !themeStatus.isEmpty { Text(themeStatus).font(.caption).foregroundStyle(.secondary) }
                }
              }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4)
          }
        } else { ContentUnavailableView("No notes in this vault", systemImage: "doc") }
      }
    }.padding(20).frame(minWidth: 520, idealWidth: 630, minHeight: 350, idealHeight: 475)
      .background { WorkspaceBackdrop() }
      .task(id: session.catalogRevision) {
        guard let vault = session.vault else { return }
        let pages = session.catalog.notes
        let task = Task.detached(priority: .utility) { AtlasLinks(vault: vault, pages: pages) }
        let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if !Task.isCancelled { links = result }
      }.onChange(of: page?.url) { _, _ in resetTheme() }
      .onChange(of: showTheme) { _, visible in if !visible { resetTheme() } }
      .onDisappear { resetTheme() }
  }

  private func diagram(_ center: NoteFile, linked: [NoteFile], topics: [NoteFile]) -> some View {
    let neighbours = linked.map { ($0.title, $0.url as URL?, Color.accentColor) } +
      topics.map { ($0.title, $0.url as URL?, Color.teal) } +
      (showTheme ? [(session.vaultStyle.theme?.rawValue ?? "Notebook", nil as URL?, Color.orange)] : [])
    return GeometryReader { geo in
      let middle = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
      let points = neighbours.indices.map { i in
        let angle = Double(i) * 2 * .pi / Double(neighbours.count) - .pi / 2
        return CGPoint(x: middle.x + cos(angle) * max(0, middle.x - 43),
                       y: middle.y + sin(angle) * (middle.y - 16))
      }
      ZStack {
        Canvas { ctx, _ in
          for i in neighbours.indices {
            var line = Path()
            line.move(to: middle); line.addLine(to: points[i])
            ctx.stroke(line, with: .color(neighbours[i].2.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 1.5, dash: i < linked.count ? [] : [3, 3]))
          }
        }.accessibilityHidden(true)
        Text(center.title).font(.caption.weight(.bold)).lineLimit(2)
          .padding(6).frame(maxWidth: 96).background(.regularMaterial, in: Capsule()).position(middle)
        ForEach(neighbours.indices, id: \.self) { i in
          let entry = neighbours[i]
          Button {
            if let url = entry.1 { selected = url } else { suggestTheme(for: center) }
          } label: {
            Text(entry.0).font(.caption2.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
              .frame(width: 76).padding(3).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
              .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(entry.2.opacity(0.55)) }
          }.buttonStyle(.plain).disabled(entry.1 == nil && generation != nil).position(points[i])
        }
      }
    }.frame(height: 151).background(.quaternary.opacity(0.42), in: RoundedRectangle(cornerRadius: 12))
  }
  private func node(_ page: NoteFile) -> some View {
    Button { selected = page.url } label: {
      Label(page.title, systemImage: "doc.text").lineLimit(2)
    }.buttonStyle(.link).help(session.relativePath(page))
  }

  private func branch<Content: View>(_ title: String, symbol: String, color: Color,
                                      @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(title, systemImage: symbol).font(.headline).foregroundStyle(color)
      VStack(alignment: .leading, spacing: 6, content: content).padding(.leading, 12)
        .overlay(alignment: .leading) { Capsule().fill(color.opacity(0.55)).frame(width: 2) }
    }.transition(reduceMotion ? .identity : .opacity)
  }
  private func resetTheme() { generation?.cancel(); generation = nil; proposed = nil; themeStatus = "" }
  private func suggestTheme(for page: NoteFile) {
    let choices: [NoteTheme] = [.observatory, .herbarium, .drafting, .zine]
    themeStatus = "Choosing locally…"
    generation = Task {
      let prompt = "Choose one theme. Observatory for reflection or space, Herbarium for life sciences, Drafting Room for engineering, Print Studio for essays. Reply with its name only."
      do {
        let reply = try await AssistantEngine.shared.answer(AssistantContext(note: page.title + "\n" + page.summary, question: prompt))
        guard !Task.isCancelled else { return }
        proposed = choices.first { reply.text.localizedCaseInsensitiveContains($0.rawValue) }
        themeStatus = proposed == nil ? "The model did not select a theme. Try again." : "Local suggestion for " + page.title
      } catch {
        guard !Task.isCancelled else { return }
        themeStatus = error.localizedDescription
      }
      generation = nil
    }
  }
}
