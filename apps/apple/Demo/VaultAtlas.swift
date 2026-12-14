import SwiftUI

struct VaultAtlas: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  @State private var selected: URL?
  @State private var links: AtlasLinks?
  @StateObject private var results = ConnectionResults()
  @State private var showLinks = true
  @State private var showTopics = true
  @State private var showTheme = true
  @State private var proposed: NoteTheme?
  @State private var generation: Task<Void, Never>?
  @State private var themeStatus = ""
  @State private var unlinkedOnly = false
  @State private var expanded = true
  @AppStorage("AetherNotes.map.arrangement") private var arrangement = AtlasArrangement.brain
  @AppStorage("AetherNotes.map.labels") private var labels = true
  @AppStorage("AetherNotes.map.folders") private var folderColors = true
  @State private var depth = AtlasDepth.all
  @State private var localMap: AtlasLinks?
  @State private var mapRevision = UUID()
  @State private var localRevision: LocalRequest?
  var showRelated: (() -> Void)? = nil

  private struct LocalRequest: Hashable {
    let revision: UUID
    let centre: URL?
    let depth: AtlasDepth
    let saved: Bool
    let topics: [URL]
  }
  private var request: LocalRequest {
    LocalRequest(revision: mapRevision, centre: depth == .all ? nil : page?.url, depth: depth, saved: showLinks,
                 topics: depth == .all || !showTopics || results.current != page?.url ? [] : results.pages.filter { !$0.isSaved }.map(\.id))
  }
  private var map: AtlasLinks? {
    if depth == .all { return links }
    return request == localRevision ? localMap : nil
  }
  private var screenSize: CGSize { (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1024, height: 750) }
  private var panelHeight: CGFloat { min(782, max(410, screenSize.height - 115)) }
  private var look: StudioLook { session.vaultStyle.look }
  private var accent: Color { session.vaultStyle.effectiveAccent }
  private var contrast: Color { look.contrasting }

  private var page: NoteFile? {
    (selected ?? session.note).flatMap(session.indexedNote) ?? session.catalog.notes.first
  }
  private var visiblePages: [NoteFile] {
    let notes = links?.pages ?? session.catalog.notes
    guard !query.isEmpty || unlinkedOnly else { return notes }
    return notes.filter { item in
      (!unlinkedOnly || links?.neighbours[item.url] == nil) &&
        (query.isEmpty || item.title.localizedCaseInsensitiveContains(query) ||
          session.relativePath(item).localizedCaseInsensitiveContains(query))
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Image(systemName: arrangement.symbol).font(.title2)
          .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace)).foregroundStyle(contrast)
          .frame(width: 35, height: 35).background(contrast.opacity(0.1), in: Circle())
        VStack(alignment: .leading, spacing: 2) {
          Text("Vault map").font(.system(size: 19, weight: .semibold, design: look.design))
          Text(session.vault?.lastPathComponent ?? "Your notes").font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        if let showRelated {
          Button("Related notes", systemImage: "link") { showRelated() }
            .buttonStyle(StudioActionStyle(small: true)).help("Compare the open note with its sources")
        }
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(prominent: true)).keyboardShortcut(.cancelAction)
      }
      HStack(spacing: 12) {
        StudioTabs(items: AtlasArrangement.allCases, selected: $arrangement, title: { $0.rawValue })
          .frame(maxWidth: 205)
        StudioTabs(items: AtlasDepth.allCases, selected: $depth, title: { $0.rawValue })
          .frame(maxWidth: 278)
          .help("One hop shows immediate neighbours. Two hops adds their saved links.")
        Spacer(minLength: 1)
        Menu {
          Toggle("Show labels", isOn: $labels)
          Toggle("Colour by folder", isOn: $folderColors)
          Divider()
          Toggle("Saved links", isOn: $showLinks)
          Toggle("Topic matches", isOn: $showTopics)
          Toggle("Theme suggestions", isOn: $showTheme)
        } label: { Label("Layers", systemImage: "square.3.layers.3d") }
          .fixedSize().menuStyle(.borderlessButton)
      }
      HStack(alignment: .top, spacing: 14) {
        pageList.frame(width: min(222, max(162, screenSize.width * 0.19)))
        if let page {
          ScrollView {
            VStack(alignment: .leading, spacing: 14) {
              HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                  Text(page.title).font(.system(size: 17, weight: .semibold, design: look.design)).lineLimit(2)
                  Text(session.relativePath(page)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Button("Open note", systemImage: "arrow.up.right") {
                  session.openLinkedPage(page.url)
                  if session.note == page.url { dismiss() }
                }.buttonStyle(StudioActionStyle(prominent: true, small: true)).fixedSize()
              }.padding(.horizontal, 2)
              let topics = results.current == page.url ? results.pages.filter { !$0.isSaved } : []
              if let map {
                AtlasGraph(links: map, selected: page.url, topics: showTopics ? topics : [],
                           saved: showLinks, look: look, select: choose, showLabels: labels, colorFolders: folderColors)
                  .id(depth == .all ? mapRevision.uuidString : "\(mapRevision)-\(depth)-\(page.url)")
                  .frame(height: expanded ? max(276, panelHeight - 248) : min(318, max(223, panelHeight * 0.43)))
                  .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.955)))
                HStack(spacing: 12) {
                  if showLinks { Label("Saved", systemImage: "line.diagonal").foregroundStyle(accent) }
                  if showTopics { Label("Suggested", systemImage: "ellipsis").foregroundStyle(contrast) }
                  if !showLinks && !showTopics { Text("All links hidden").foregroundStyle(.secondary) }
                  Spacer(minLength: 2)
                  Button(expanded ? "Compact" : "Expand", systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.33, bounce: 0.12)) { expanded.toggle() }
                  }.buttonStyle(.plain).foregroundStyle(accent).help("Change the map size")
                }.font(.caption).padding(.horizontal, 5)
                Text(map.pages.count <= 512 && map.edges <= 3500
                  ? "Select a note to explore its links. Drag dots to arrange this view. Pinch to zoom."
                  : "Select a note to explore its links. Pinch to zoom and drag to pan.")
                  .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
              } else {
                ProgressView("Drawing connections…").frame(maxWidth: .infinity, minHeight: 220)
              }
              if showLinks {
                let urls = links?.neighbours[page.url] ?? []
                branch("Saved links", symbol: "link", color: accent) {
                  if links == nil { ProgressView().controlSize(.small) }
                  else if urls.isEmpty { Text("No incoming or outgoing links").foregroundStyle(.secondary) }
                  else {
                    ForEach(urls.sorted(by: { $0.path < $1.path }), id: \.self) { url in
                      if let target = session.indexedNote(url) {
                        node(target)
                        if showTopics, let match = results.pages.first(where: { $0.id == url && $0.isIdea }) {
                          explain(match, from: page)
                        }
                      }
                    }
                  }
                }
              }
              if showTopics {
                let matches = topics
                branch("Topic matches", symbol: "sparkle.magnifyingglass", color: contrast) {
                  if results.comparing { ProgressView("Comparing passages…").controlSize(.small) }
                  if matches.isEmpty && !results.comparing { Text("No additional matches").foregroundStyle(.secondary) }
                  ForEach(matches) { match in
                    node(match.page)
                    explain(match, from: page)
                    if let idea = match.idea {
                      Text(verbatim: idea.evidence).lineLimit(3).font(.callout).textSelection(.enabled)
                    }
                  }
                  if let issue = results.modelError { Text(issue).font(.caption).foregroundStyle(.secondary) }
                }
              }
              if showTheme {
                branch("Theme for this topic", symbol: "paintpalette", color: accent) {
                  Label(look.name, systemImage: look.badge).font(.callout)
                  if let preset = proposed {
                    Button("Apply \(preset.emblem ?? "") \(preset.rawValue)") {
                      var style = session.vaultStyle
                      style.choose(preset)
                      session.setVaultStyle(style)
                      proposed = nil
                      themeStatus = "Applied to this vault"
                    }
                  } else {
                    Button(generation == nil ? "Suggest a theme" : "Choosing…", systemImage: look.icon("sparkles")) { suggestTheme(for: page) }
                      .disabled(generation != nil)
                  }
                  if !themeStatus.isEmpty { Text(themeStatus).font(.caption).foregroundStyle(.secondary) }
                }
              }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 3).padding(.vertical, 3)
              .buttonStyle(StudioActionStyle(small: true))
          }
        } else { ContentUnavailableView("No notes in this vault", systemImage: "doc") }
      }
    }.foregroundStyle(look.ink).padding(19)
      .frame(width: min(1080, max(620, screenSize.width - 76)), height: panelHeight)
      .background { WorkspaceBackdrop() }
      .task(id: "\(page?.url.path ?? ""):\(session.catalogRevision):\(showTopics):\(session.semanticSuggestions)") {
        if showTopics, let page { await results.refresh(session, note: page.url) }
      }
      .task(id: "\(session.catalogRevision):\(arrangement.rawValue)") {
        guard let vault = session.vault else { return }
        let pages = session.catalog.notes, shape = arrangement
        let task = Task.detached(priority: .userInitiated) { AtlasLinks(vault: vault, pages: pages, arrangement: shape) }
        let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.09)) {
          links = result
          mapRevision = UUID()
        }
      }
      .task(id: request) {
        let goal = request
        guard let links, let url = goal.centre else { localMap = nil; localRevision = nil; return }
        let job = Task.detached(priority: .userInitiated) {
          links.neighbourhood(of: url, depth: goal.depth, topics: goal.topics, saved: goal.saved)
        }
        let view = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        guard !Task.isCancelled, request == goal else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
          localMap = view; localRevision = goal
        }
      }.onChange(of: page?.url) { _, _ in resetTheme() }
      .onChange(of: showTheme) { _, visible in if !visible { resetTheme() } }
      .onDisappear { resetTheme() }
  }

  private func choose(_ url: URL) {
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
      if unlinkedOnly && links?.neighbours[url] != nil { unlinkedOnly = false }
      if !query.isEmpty && !visiblePages.contains(where: { $0.url == url }) { query = "" }
      selected = url
    }
  }

  private var pageList: some View {
    let notes = visiblePages
    return VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Find a note", text: $query).textFieldStyle(.plain)
          .onSubmit { if let first = notes.first { choose(first.url) } }
        if !query.isEmpty {
          Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
            .buttonStyle(.borderless).labelStyle(.iconOnly)
        }
      }.padding(9).background(look.ink.opacity(0.06), in: Capsule())
      StudioTabs(items: [false, true], selected: $unlinkedOnly, title: { $0 ? "Unlinked" : "All" })
        .help("Filter the note list. The map keeps all notes in view.")
        .onChange(of: unlinkedOnly) {
          if let first = visiblePages.first, !visiblePages.contains(where: { $0.url == page?.url }) { choose(first.url) }
        }
      Text(notes.count == 1 ? "1 note" : "\(notes.count) notes").font(.caption).foregroundStyle(.secondary).padding(.leading, 6)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(notes) { item in
              let active = item.url == page?.url
              Button { choose(item.url) } label: {
                HStack(spacing: 7) {
                  EmblemMark(icon: session.emblems[item.url], fallback: look.icon("doc.text"), look: look)
                    .font(.callout)
                    .foregroundStyle(folderColors ? AtlasInk.palette(look)[links?.folderGroup[item.url] ?? 0] : accent)
                    .frame(width: 18)
                  VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.callout.weight(.medium)).lineLimit(1)
                    Text(item.url.deletingLastPathComponent().lastPathComponent)
                      .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                  }
                  Spacer(minLength: 0)
                  if let count = links?.neighbours[item.url]?.count {
                    Text(String(count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                  }
                }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
                  .background(active ? accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 12))
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).id(item.url).help(session.relativePath(item))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            if notes.isEmpty { Text(unlinkedOnly ? "No unlinked notes" : "No matching notes").font(.callout).foregroundStyle(.secondary) }
          }
        }.onChange(of: page?.url, initial: true) { _, value in if let value { proxy.scrollTo(value) } }
      }
    }.padding(10).modifier(StudioSurface(radius: look.radius))
  }

  private func explain(_ match: RelatedPage, from page: NoteFile) -> some View {
    HStack {
      Text(match.reason).font(.caption.weight(.medium)).foregroundStyle(.secondary)
      if let idea = match.idea {
        Spacer()
        Button("Explain link", systemImage: look.icon("sparkles")) {
          session.afterMap = .linked(page.title, to: idea)
          dismiss()
        }.buttonStyle(StudioActionStyle(small: true))
      }
    }
  }

  private func node(_ page: NoteFile) -> some View {
    Button { choose(page.url) } label: {
      Label(page.title, systemImage: look.icon("doc.text")).lineLimit(2)
    }.buttonStyle(.link).help(session.relativePath(page))
  }

  private func branch<Content: View>(_ title: String, symbol: String, color: Color,
                                      @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(title, systemImage: symbol).font(.headline).foregroundStyle(color)
      VStack(alignment: .leading, spacing: 6, content: content).padding(.leading, 12)
        .overlay(alignment: .leading) { Capsule().fill(color.opacity(0.55)).frame(width: 2) }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
      .modifier(StudioSurface(radius: 16, tint: color))
      .transition(reduceMotion ? .identity : .opacity)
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
