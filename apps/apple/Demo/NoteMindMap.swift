import SwiftUI

/// A page's neighbourhood, with the precise two source passages behind a suggested edge.
struct NoteMindMap: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @StateObject private var results = ConnectionResults()
  @State private var selection: URL?
  @State private var sourceError: String?
  @State private var missingTarget = false
  @State private var currentNote = false
  private enum Filter: String, CaseIterable { case all = "All", saved = "Saved", suggested = "Suggested", ideas = "Same idea" }
  @State private var filter = Filter.all
  @State private var start = 0
  @State private var lineProgress: CGFloat = 0
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var look: StudioLook { session.vaultStyle.look }
  private var accent: Color { session.vaultStyle.effectiveAccent }
  private var mint: Color { look.contrasting }
  private var matches: [RelatedPage] {
    results.pages.filter { match in
      switch filter {
      case .all: true
      case .saved: match.isSaved
      case .suggested: !match.isSaved
      case .ideas: match.isIdea
      }
    }
  }
  private var branch: [RelatedPage] {
    let from = matches.indices.contains(start) ? start : 0
    return Array(matches.dropFirst(from).prefix(6))
  }
  private var focused: RelatedPage? {
    branch.first { $0.id == selection } ?? branch.first(where: \.isIdea) ?? branch.first
  }

  @State private var displayingVault = false

  var body: some View {
    Group {
      if displayingVault {
        VaultAtlas(session: session, showRelated: { displayingVault = false })
      } else { neighbourhood }
    }.animation(reduceMotion ? nil : .snappy(duration: 0.23), value: displayingVault)
  }

  private var neighbourhood: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack(spacing: 10) {
        Image(systemName: look.icon("point.3.connected.trianglepath.dotted")).font(.title2).foregroundStyle(mint)
          .frame(width: 35, height: 35).background(mint.opacity(0.1), in: Circle())
        Text("Mind map").font(.system(size: 19, weight: .semibold, design: look.design))
        Spacer()
        Button("Vault map", systemImage: "brain") { displayingVault = true }
          .buttonStyle(StudioActionStyle(small: true))
        StudioTabs(items: [false, true], selected: $currentNote, title: { $0 ? "Outline" : "Related notes" }).frame(width: 200)
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(prominent: true)).keyboardShortcut(.cancelAction)
      }
      if currentNote {
        MindMapPortView(session: session)
      } else {
        HStack(spacing: 9) {
          StudioTabs(items: Filter.allCases, selected: $filter, title: { $0.rawValue })
            .frame(maxWidth: 356)
            .onChange(of: filter) { start = 0; selection = nil; missingTarget = false }
          Spacer(minLength: 4)
          if results.comparing { ProgressView().controlSize(.small).accessibilityLabel("Comparing passages") }
          if matches.count > 6 {
            Button("Previous connections", systemImage: "chevron.left") { start = max(0, start - 6); selection = nil }
              .disabled(start == 0).labelStyle(.iconOnly).buttonStyle(.borderless)
            Text("\(start / 6 + 1) / \((matches.count + 5) / 6)").font(.callout).monospacedDigit()
            Button("More connections", systemImage: "chevron.right") { start += 6; selection = nil }
              .disabled(start + 6 >= matches.count).labelStyle(.iconOnly).buttonStyle(.borderless)
          } else {
            Text("\(matches.count) " + (matches.count == 1 ? "connection" : "connections")).foregroundStyle(.secondary).font(.callout)
          }
        }
        if let issue = results.modelError { Text(issue).font(.caption).foregroundStyle(.secondary) }
        if let sourceError {
          Label(sourceError, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.secondary)
        }
        if missingTarget {
          ContentUnavailableView {
            Label("This link has changed", systemImage: "link")
          } description: {
            Text("Check the linked file or choose another connection.")
          } actions: {
            Button("Show all connections") { missingTarget = false; selection = nil; start = 0 }
          }
        } else if session.inspectMapLink != nil || branch.isEmpty {
          if results.comparing {
            ProgressView("Comparing passages on this Mac…").frame(maxWidth: .infinity, maxHeight: .infinity)
          } else if filter != .all {
            ContentUnavailableView {
              Label("No \(filter.rawValue.lowercased()) connections", systemImage: "line.3.horizontal.decrease.circle")
            } actions: { Button("Show all") { filter = .all } }
          } else {
            ContentUnavailableView("No connections yet", systemImage: "point.3.connected.trianglepath.dotted",
              description: Text(session.semanticSuggestions ? "Add a paragraph or a class script. Strong matches can link automatically." : "Turn on Match by meaning in Settings to compare passages."))
          }
        } else {
          graph
            .task(id: branch.map(\.id)) {
              lineProgress = reduceMotion ? 1 : 0
              if !reduceMotion {
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.46)) { lineProgress = 1 }
              }
            }
          if let focused { evidence(focused) }
        }
        HStack(spacing: 12) {
          Toggle("Auto-link", isOn: $session.automaticLinks).toggleStyle(.switch).controlSize(.small)
            .help("Save strong matches after writing and after class. Remove a generated link to hide it.")
          Spacer()
          if !session.linkStatus.isEmpty { Text(session.linkStatus).lineLimit(2) }
          else {
            Label("Saved", systemImage: "line.diagonal")
            Label("Suggested", systemImage: "ellipsis")
            Label("Same idea", systemImage: "sparkles").foregroundStyle(mint)
          }
        }.font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(19).frame(minWidth: 584, idealWidth: 765, minHeight: 485, idealHeight: 614)
    .background { WorkspaceBackdrop() }
    .task(id: "\(note.path):\(session.catalogRevision):\(session.semanticSuggestions)") {
      await results.refresh(session, note: note, includeAllSaved: true)
      guard !Task.isCancelled else { return }
      if let requested = session.inspectMapLink ?? selection {
        if let index = matches.firstIndex(where: { $0.id == requested }) {
          start = (index / 6) * 6
          selection = requested
          missingTarget = false
        } else if session.inspectMapLink != nil { missingTarget = true }
        else { selection = nil }
        session.inspectMapLink = nil
      }
    }.onDisappear { session.inspectMapLink = nil }
  }

  private var graph: some View {
    let items = branch
    let focus = focused?.id
    return GeometryReader { geometry in
      let size = geometry.size
      let center = CGPoint(x: size.width * (items.count == 1 ? 0.29 : 0.5), y: size.height / 2)
      let width = min(178, size.width * 0.29)
      let points: [CGPoint] = items.indices.map { i in
        let right = i.isMultiple(of: 2)
        let count = right ? (items.count + 1) / 2 : items.count / 2
        let x = items.count == 1 ? size.width * 0.71 : (right ? size.width - width / 2 - 14 : width / 2 + 14)
        let y = size.height * (CGFloat(i / 2) + 0.5) / CGFloat(max(1, count))
        return CGPoint(x: x, y: y)
      }
      ZStack {
        Canvas { context, size in
          var grid = Path()
          for x in stride(from: CGFloat(12), to: size.width, by: 17) {
            for y in stride(from: CGFloat(12), to: size.height, by: 17) {
              grid.addEllipse(in: CGRect(x: x, y: y, width: 1.35, height: 1.35))
            }
          }
          context.fill(grid, with: .color(.secondary.opacity(0.23)))
        }.accessibilityHidden(true)
        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
          let target = points[i]
          let x = (target.x + center.x) / 2
          let color = item.isIdea ? mint : accent
          Path { path in
            path.move(to: center)
            path.addCurve(to: target, control1: CGPoint(x: x, y: center.y), control2: CGPoint(x: x, y: target.y))
          }
          .trim(from: 0, to: lineProgress)
          .stroke(color.opacity(item.id == focus ? 0.98 : 0.5),
                  style: StrokeStyle(lineWidth: item.id == focus ? 2.6 : 1.6, lineCap: .round, dash: item.isSaved ? [] : [3, 5]))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
        VStack(spacing: 4) {
          Image(systemName: look.icon("doc.text")).foregroundStyle(accent)
          Text(session.title).font(.headline).lineLimit(2).multilineTextAlignment(.center)
        }.padding(10).frame(width: width).modifier(StudioSurface(radius: 16))
          .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(accent.opacity(0.7), lineWidth: 1.5) }
          .position(center)
        ForEach(Array(items.enumerated()), id: \.element.id) { i, result in
          let color = result.isIdea ? mint : accent
          let selected = focus == result.id
          Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { selection = result.id }
          } label: {
            VStack(alignment: .leading, spacing: 3) {
              Label(result.isSaved ? (result.isIdea ? "Same idea · saved" : "Linked") : "Suggested",
                    systemImage: result.isIdea ? look.icon("sparkles") : "link")
                .font(.caption2.weight(.medium)).foregroundStyle(color)
              Text(result.page.title).font(.callout.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            }
            .frame(width: width - 20, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
            .background(color.opacity(selected ? 0.20 : 0.075), in: RoundedRectangle(cornerRadius: 13))
            .background(look.paper, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(color.opacity(selected ? 0.85 : 0.24), lineWidth: selected ? 1.6 : 1) }
            .scaleEffect(!reduceMotion && selected ? 1.03 : 1)
          }.buttonStyle(.plain).position(points[i]).help(session.relativePath(result.page))
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
    }
    .frame(minHeight: 201, maxHeight: .infinity)
    .background(session.vaultStyle.theme?.paper ?? NotebookPalette.paper, in: RoundedRectangle(cornerRadius: 18))
    .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.separator.opacity(0.6)) }
  }

  private func evidence(_ match: RelatedPage) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label(match.reason, systemImage: match.isIdea ? "sparkles" : "link")
          .font(.headline).foregroundStyle(match.isIdea ? mint : accent).lineLimit(1)
        Spacer()
        if !match.isSaved {
          Button("Hide") { session.dismissConnection(match.id, for: note); selection = nil }
          if match.idea != nil {
            Button("Save link", systemImage: "link.badge.plus") {
              if session.save() { session.connectTopics(manual: true, accepting: match.id) }
            }
          }
        }
        if let idea = match.idea {
          Button("Explain link", systemImage: "sparkles") {
            session.afterMap = .linked(session.title, to: idea)
            dismiss()
          }.help("Ask the local tutor about these two passages")
        }
        Button("Open note", systemImage: "arrow.up.right") {
          session.openLinkedPage(match.id)
          if session.note == match.id { dismiss() }
        }.keyboardShortcut(.defaultAction).buttonStyle(StudioActionStyle(prominent: true, small: true))
      }.buttonStyle(StudioActionStyle(small: true))
      if let idea = match.idea {
        HStack(alignment: .top, spacing: 15) {
          passage(session.title, text: idea.source, origin: idea.sourceClass, page: note)
          Divider()
          passage(match.page.title, text: idea.evidence, origin: idea.targetClass, page: match.id)
        }.frame(height: 90)
      } else {
        passage(match.page.title, text: match.page.summary.isEmpty ? session.relativePath(match.page) : match.page.summary).frame(height: 64)
      }
    }.padding(12).modifier(StudioSurface(radius: 17, tint: match.isIdea ? mint : accent))
      .id(match.id).transition(reduceMotion ? .identity : .opacity)
  }

  private func showClass(_ origin: ClassPassage, page: URL, title: String) {
    guard let vault = session.vault else { return }
    do {
      let match = try origin.destination(page: page, title: title, vault: vault)
      guard session.save() else { sourceError = session.error ?? "Save this page first."; return }
      if session.note != page { session.openLinkedPage(page) }
      guard session.note == page else { sourceError = session.error ?? "Couldn’t open the linked note."; return }
      session.classReveal = match
      dismiss()
    } catch {
      sourceError = "That class has changed. Reopen the map to check the latest version."
    }
  }

  private func passage(_ title: String, text: String, origin: ClassPassage? = nil, page: URL? = nil) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      if let origin, let page {
        Button { showClass(origin, page: page, title: title) } label: {
          HStack(spacing: 5) {
            Image(systemName: origin.seconds == nil ? "doc.text" : "waveform")
            Text(verbatim: origin.label).lineLimit(1)
            Image(systemName: "arrow.up.right").font(.caption2)
          }.font(.callout.weight(.semibold)).foregroundStyle(mint)
        }.buttonStyle(.plain).help("Open the original class in " + title)
          .accessibilityLabel("Open " + origin.label + " in " + title)
      } else {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
      }
      ScrollView { Text(verbatim: text).font(.body).lineSpacing(2).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
