import SwiftUI

/// Links are available before local inference finishes. Search and closing
/// the sheet remain usable even while the first model load is in progress.
struct NoteConnectionsSheet: View {
    let source: URL
    let draft: String
    let book: Notebook
    let choosing: Bool
    let visit: (URL) -> Void
    let insert: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @AppStorage("aether.mobile.related") private var matching = true
    @State private var query = ""
    @State private var showMap = false
    @State private var catalog: TopicCatalog?
    @State private var suggestions: SimilarPages?
    @State private var expanded = false
    @State private var limit = 48
    @State private var failed = false

    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Group {
                if let catalog {
                    Group {
                        if showMap {
                            TopicMap(title: catalog.current.title, links: catalog.list.links,
                                     similar: matching ? (suggestions?.pages ?? []) : [],
                                     loading: matching && suggestions == nil, choosing: choosing,
                                     visit: visit, insert: insert)
                        } else {
                            noteList(catalog)
                        }
                    }
                    .task(id: Compare(matching: matching, active: phase == .active, limit: limit)) {
                        await compare(catalog)
                    }
                } else if failed {
                    ContentUnavailableView("Notes unavailable", systemImage: "doc.questionmark",
                                           description: Text("Return to the library and refresh your notes."))
                } else { ProgressView("Reading links…") }
            }
            .navigationTitle(showMap ? "Mind map" : (choosing ? "Link a note" : "Connections"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("connections.done")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(showMap ? "Show list" : "Mind map", systemImage: showMap ? "list.bullet" : "point.3.connected.trianglepath.dotted") {
                        showMap.toggle()
                    }
                    .accessibilityIdentifier("connections.map")
                    Menu {
                        Toggle("Find related ideas on this device", isOn: $matching)
                    } label: { Label("Connection options", systemImage: "ellipsis.circle") }
                    .accessibilityIdentifier("connections.options")
                }
            }
        }
        .task {
            do {
                let result = try await TopicCatalog.read(source: source, draft: draft, notes: book.notes)
                try Task.checkCancellation()
                catalog = result
            } catch is CancellationError { return }
            catch { failed = true }
        }
        .onDisappear {
            let engine = book.topics
            Task { await engine.unload() }
        }
    }

    private func compare(_ catalog: TopicCatalog) async {
        guard matching, phase == .active else {
            suggestions = nil
            await book.topics.unload(clear: true)
            return
        }
        do {
            let found = try await book.topics.suggest(catalog, limit: limit)
            try Task.checkCancellation()
            suggestions = found
        } catch is CancellationError { return }
        catch { suggestions = SimilarPages(unavailable: true) }
    }

    private func noteList(_ catalog: TopicCatalog) -> some View {
        List {
            if needle.isEmpty {
                overview(catalog)
            } else {
                let matches = (catalog.list.links + catalog.list.other).filter {
                    $0.title.localizedStandardContains(needle) || $0.excerpt.localizedStandardContains(needle)
                }
                if matches.isEmpty {
                    ContentUnavailableView.search(text: needle)
                } else {
                    Section("Matching notes") { rows(matches) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: "Title or preview")
    }

    private struct Compare: Hashable {
        let matching: Bool
        let active: Bool
        let limit: Int
    }

    @ViewBuilder private func overview(_ catalog: TopicCatalog) -> some View {
        let result = catalog.list
        if result.links.isEmpty && result.other.isEmpty {
            ContentUnavailableView("Write a second note", systemImage: "link",
                                   description: Text("Your links and related ideas will appear here."))
        }
        if !result.links.isEmpty {
            Section("Linked notes") { rows(result.links) }
        }
        if matching && !catalog.current.phrases.isEmpty && !catalog.samples.isEmpty {
            Section {
                if let suggestions {
                    if suggestions.unavailable {
                        Label("This build can show written links only.", systemImage: "info.circle")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        if suggestions.pages.isEmpty {
                            Text("No close match in the notes checked.").foregroundStyle(.secondary)
                        } else {
                            rows(suggestions.pages)
                            Button("Compare on map", systemImage: "point.3.connected.trianglepath.dotted") {
                                showMap = true
                            }.accessibilityIdentifier("connections.compare")
                        }
                        if suggestions.checked < suggestions.available {
                            if suggestions.checked < limit {
                                ProgressView("Looking at more notes…")
                            } else {
                                Button("Check more notes") { limit += 48 }
                            }
                        }
                    }
                } else { ProgressView("Finding similar ideas…") }
            } header: {
                Label("Related ideas", systemImage: "sparkles").accessibilityIdentifier("connections.suggested")
            } footer: {
                if let suggestions, !suggestions.unavailable {
                    Text("Compared passages from \(suggestions.checked) of \(suggestions.available) other notes on this device. Check the wording and values before linking.")
                }
            }
        }
        let offered = matching ? Set(suggestions?.pages.map(\.id) ?? []) : []
        let others = result.other.filter { !offered.contains($0.id) }
        if !others.isEmpty {
            Section {
                rows(Array(others.prefix(expanded ? others.count : 6)))
                if !expanded && others.count > 6 {
                    Button("Show all \(others.count) notes") { expanded = true }
                }
            } header: { Text("Other notes") }
        }
        if result.missed > 0 || result.ambiguous > 0 {
            Section {
                if result.missed > 0 {
                    Text("Some text was unavailable or too long to check.").font(.footnote)
                }
                if result.ambiguous > 0 {
                    Text("More than one note has the same name. Give each a distinct title to resolve its links.").font(.footnote)
                }
            }
        }
    }

    @ViewBuilder private func rows(_ pages: [LinkedPage]) -> some View {
        ForEach(pages) { page in
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                      : AnyLayout(HStackLayout(alignment: .center))
            layout {
                Button {
                    if choosing, page.canInsert, let markdown = page.markdown { insert(markdown) }
                    else { visit(page.url) }
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Image(systemName: symbol(page.kind))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(color(page.kind))
                                .frame(width: 30, height: 30)
                                .background(color(page.kind).opacity(0.13), in: .rect(cornerRadius: 10))
                            Text(page.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        if !page.excerpt.isEmpty {
                            Text(page.excerpt).font(.subheadline).lineLimit(3)
                                .foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        Text(page.evidence?.caution ?? description(page)).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("connections.note." + page.title)
                .accessibilityHint(choosing && page.canInsert ? "Insert a link" : "Open this note")

                if !choosing, page.canInsert, let value = page.markdown {
                    Button { insert(value); dismiss() } label: {
                        Label("Link", systemImage: "link.badge.plus")
                            .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless).accessibilityLabel("Link to " + page.title)
                    .accessibilityIdentifier("connections.insert." + page.title)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func description(_ page: LinkedPage) -> String {
        if page.markdown == nil, !page.alreadyLinked { return "Open only · use a unique, short title to link" }
        switch page.kind {
        case .both: return "Linked both ways"
        case .incoming: return "Links to this note"
        case .outgoing: return "Linked from this note"
        case .possible: return choosing ? "Tap to link" : "Similar passage"
        case .other: return choosing ? "Tap to link" : page.modified.formatted(date: .abbreviated, time: .shortened)
        }
    }

    private func color(_ kind: LinkedPage.Kind) -> Color {
        switch kind {
        case .both: .teal
        case .outgoing: .blue
        case .incoming: .green
        case .possible: .indigo
        case .other: .secondary
        }
    }

    private func symbol(_ kind: LinkedPage.Kind) -> String {
        switch kind {
        case .both: "arrow.left.arrow.right"
        case .outgoing: "arrow.up.forward"
        case .incoming: "arrow.down.backward"
        case .possible: "sparkles"
        case .other: "doc.text"
        }
    }
}

/// The graph uses a fixed local neighbourhood and native buttons. It does
/// no per-frame physics work when the user is reading the two passages.
private struct TopicMap: View {
    let title: String
    let links: [LinkedPage]
    let similar: [LinkedPage]
    let loading: Bool
    let choosing: Bool
    let visit: (URL) -> Void
    let insert: (String) -> Void

    @StudioQuiet private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    @State private var selected: URL?
    @State private var chunk = 0

    private var pages: [LinkedPage] {
        // Keep an example of each kind on the first screen.
        Array(links.prefix(2)) + Array(similar.prefix(2)) + Array(links.dropFirst(2)) + Array(similar.dropFirst(2))
    }
    private var part: [LinkedPage] { Array(pages.dropFirst(chunk * 4).prefix(4)) }
    private var chosen: LinkedPage? { part.first { $0.id == selected } ?? part.first { $0.evidence != nil } ?? part.first }
    private var motion: Animation? { reduceMotion ? nil : StudioTiming.spring }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let item = chosen {
                    if textSize.isAccessibilitySize {
                        Text(title).font(.title3.bold())
                        ForEach(part) { target in
                            Button {
                                selected = target.id
                            } label: {
                                Label(target.title, systemImage: target.id == item.id ? "checkmark.circle.fill" : "circle")
                                    .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } else {
                        diagram(item)
                        HStack(spacing: 18) {
                            Label("Written link", systemImage: "link")
                            Label("Suggested", systemImage: "sparkles")
                        }
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                    }
                    if pages.count > 4 { paging }
                    detail(item).id(item.id)
                        .transition(reduceMotion ? .identity : .opacity)
                } else if loading {
                    ProgressView("Matching ideas…").frame(maxWidth: .infinity).padding(.vertical, 60)
                } else {
                    ContentUnavailableView("No connections yet", systemImage: "link",
                                           description: Text("Use the list to link a note or write about the same topic in another note."))
                }
            }
            .animation(motion, value: selected)
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .onChange(of: pages.count) { _, _ in
            if chunk * 4 >= pages.count { chunk = 0 }
        }
    }

    private var paging: some View {
        HStack {
            Button("Previous", systemImage: "chevron.left") {
                chunk -= 1
                selected = nil
            }.disabled(chunk == 0)
            Spacer()
            Text("\(chunk + 1) of \((pages.count + 3) / 4)").font(.footnote.monospacedDigit())
            Spacer()
            Button("Next", systemImage: "chevron.right") {
                chunk += 1
                selected = nil
            }.disabled((chunk + 1) * 4 >= pages.count)
        }.labelStyle(.iconOnly).buttonStyle(.bordered)
    }

    private func diagram(_ item: LinkedPage) -> some View {
        let group = part
        let count = group.count
        return GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let center = CGPoint(x: width * 0.5, y: height * (count == 1 ? 0.72 : 0.5))
            let slots = (0..<count).map { i in
                let isTop = i == 0 || (i == 1 && count >= 3)
                let single = count == 1 || (count == 3 && i == 2)
                let x: CGFloat = single ? 0.5 : (i.isMultiple(of: 2) ? 0.26 : 0.74)
                return CGPoint(x: width * x, y: height * (isTop ? 0.18 : 0.82))
            }
            ZStack {
                LinearGradient(colors: [Color(red: 0.04, green: 0.07, blue: 0.20),
                                        Color(red: 0.12, green: 0.15, blue: 0.41),
                                        Color(red: 0.16, green: 0.14, blue: 0.36)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if !opaque {
                    RadialGradient(colors: [.teal.opacity(0.42), .clear], center: .trailing,
                                   startRadius: 0, endRadius: width * 0.65)
                }
                Canvas { c, _ in
                    for n in 0..<45 {
                        let dot = CGRect(x: CGFloat((n * 137 + 19) % 211) / 211 * width,
                                         y: CGFloat((n * 91 + 17) % 223) / 223 * height, width: 1.8, height: 1.8)
                        c.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.28)))
                    }
                    for (i, p) in slots.enumerated() {
                        let suggested = group[i].kind == .possible
                        let selected = group[i].id == item.id
                        let halfway = (p.y + center.y) * 0.5
                        var line = Path()
                        line.move(to: center)
                        line.addCurve(to: p, control1: CGPoint(x: center.x, y: halfway),
                                      control2: CGPoint(x: p.x, y: halfway))
                        c.stroke(line, with: .color((suggested ? Color.orange : .mint).opacity(selected ? 1 : 0.64)),
                                 style: StrokeStyle(lineWidth: selected ? 2.5 : 1.7, lineCap: .round,
                                                    dash: suggested ? [4, 5] : []))
                    }
                }.accessibilityHidden(true)
                ForEach(Array(group.enumerated()), id: \.element.id) { i, node in
                    let on = node.id == item.id
                    let accent = node.kind == .possible ? Color.orange : .mint
                    Button { selected = node.id } label: {
                        HStack(spacing: 6) {
                            Image(systemName: node.kind == .possible ? "sparkles" : "link")
                                .foregroundStyle(accent)
                            Text(node.title).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(width: width * 0.44, height: 58)
                        .background(Color(red: 0.075, green: 0.107, blue: 0.25),
                                    in: .rect(cornerRadius: 17))
                        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .stroke(on ? accent : .white.opacity(0.32), lineWidth: on ? 2 : 1))
                        .scaleEffect(on && !reduceMotion ? 1.025 : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(node.title)
                    .accessibilityIdentifier("map.node." + node.title)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .position(slots[i])
                }
                Text(title).font(.headline).lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(Color(red: 0.05, green: 0.09, blue: 0.20))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: width * 0.62)
                    .background(.white, in: .rect(cornerRadius: 19))
                    .position(center)
            }
            .clipShape(.rect(cornerRadius: 27, style: .continuous))
        }
        .frame(height: count == 1 ? 210 : 268)
    }

    private func detail(_ page: LinkedPage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let pair = page.evidence {
                Label("Similar passages", systemImage: "sparkles").font(.headline)
                passage(title, pair.source)
                Divider()
                passage(page.title, pair.destination)
                if let warning = pair.caution {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.primary, .orange)
                }
            } else {
                Label(direction(page.kind), systemImage: "link").font(.headline)
                passage(page.title, page.excerpt)
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions(page) }
                VStack(alignment: .leading) { actions(page) }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }

    @ViewBuilder private func actions(_ page: LinkedPage) -> some View {
        if let value = page.markdown, page.canInsert {
            Button("Link note", systemImage: "link") { insert(value); dismiss() }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("map.link")
        }
        if !choosing {
            Button("Open note", systemImage: "arrow.up.forward") { visit(page.url); dismiss() }
                .buttonStyle(.bordered).accessibilityIdentifier("map.open")
        }
    }

    private func passage(_ heading: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(heading).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if !text.isEmpty { Text(text).font(.body).textSelection(.enabled) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func direction(_ kind: LinkedPage.Kind) -> String {
        switch kind {
        case .both: "Linked both ways"
        case .incoming: "Links to this note"
        default: "Linked from this note"
        }
    }
}
