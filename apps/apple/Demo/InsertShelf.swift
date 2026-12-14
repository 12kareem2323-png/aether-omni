import SwiftUI

/// The catalogue holds no session or note text. Typing in the page doesn't
/// require rebuilding its search index or saving a list of recently read notes.
struct InsertShelf: View {
  let drag: InsertDrag
  let accent: Color
  let insert: (BlockKind) -> Void
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("AetherNotes.insertPins") private var pins = ""
  @AppStorage("AetherNotes.insertAsList") private var preferRows = false
  @State private var collapsed = Set<String>()
  @State private var editing = false
  @State private var query = ""
  @State private var choice = 0
  @FocusState private var searching: Bool
  private var look: StudioLook { StudioLook(preset: theme) }
  private var pinned: [BlockKind] { BlockKind.decodePins(pins) }
  private var filtering: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private var motion: Animation? { reduced ? nil : .spring(duration: 0.24, bounce: 0.08) }
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

  var body: some View {
    let hits = filtering ? BlockKind.matches(query) : []
    let saved = pinned
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 7) {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
          TextField("Find a block", text: $query).textFieldStyle(.plain).focused($searching)
            .onSubmit { if hits.indices.contains(choice) { select(hits[choice]) } }
            .onKeyPress(.downArrow) { move(1, count: hits.count) }
            .onKeyPress(.upArrow) { move(-1, count: hits.count) }
            .onExitCommand { query = ""; searching = false }
            .onChange(of: query) { choice = 0 }
          if !query.isEmpty {
            Button("Clear search", systemImage: "xmark.circle.fill") { query = ""; searching = true }
              .buttonStyle(.plain).labelStyle(.iconOnly)
          }
        }.padding(.vertical, 8).padding(.horizontal, 10)
          .background(look.paper.opacity(0.60), in: RoundedRectangle(cornerRadius: 12))
          .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(searching ? 0.63 : 0.12)) }
        Menu {
          Button(editing ? "Finish pinning" : "Choose pinned blocks…", systemImage: "pin") {
            withAnimation(motion) { editing.toggle() }
          }
          Button(preferRows ? "Show grid" : "Show list", systemImage: preferRows ? "square.grid.2x2" : "list.bullet") {
            withAnimation(motion) { preferRows.toggle() }
          }
          Divider()
          Button("Expand groups") { withAnimation(motion) { collapsed.removeAll() } }
          Button("Collapse groups") { withAnimation(motion) { collapsed = Set(BlockKind.sections.map(\.id)) } }
        } label: {
          Image(systemName: "slider.horizontal.3").frame(width: 22, height: 25)
        }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
          .accessibilityLabel("Organise Insert").help("Pin blocks, switch layouts or fold groups")
      }.padding(.horizontal, 12)
      if editing {
        HStack {
          Text("Choose blocks to pin").font(.callout)
          Spacer()
          Button("Done") { withAnimation(motion) { editing = false } }
            .buttonStyle(StudioActionStyle(small: true))
        }.padding(.horizontal, 12)
      }
      ScrollViewReader { scroll in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 13) {
            if filtering {
              if hits.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                  Text("No matching blocks").font(.headline)
                  Text("Try “maths”, “quiz” or “board”.").foregroundStyle(.secondary)
                  Button("Show everything") { query = ""; searching = true }.buttonStyle(.link)
                }.padding(.vertical, 8)
              } else {
                items(hits, saved: saved, rows: true)
              }
            } else {
              if !editing && !saved.isEmpty {
                Label("Pinned", systemImage: "pin.fill").font(.subheadline.weight(.semibold))
                  .foregroundStyle(accent).padding(.top, 4)
                items(saved, saved: saved, rows: preferRows)
                Divider()
              }
              ForEach(BlockKind.sections) { section in
                let group = section.blocks.filter { editing || !saved.contains($0) }
                if !group.isEmpty {
                  sectionView(section.id, blocks: group, saved: saved)
                }
              }
              if !editing {
                Text("Click to insert. Drag onto a paragraph to insert below it. Right-click a block to pin it.")
                  .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
              }
            }
          }.padding(.horizontal, 12).padding(.vertical, 5)
        }
        .onChange(of: choice) { _, index in
          if hits.indices.contains(index) { scroll.scrollTo(hits[index], anchor: nil) }
        }
        .onChange(of: query) { _, _ in
          if let first = hits.first { scroll.scrollTo(first, anchor: .top) }
        }
      }
    }.animation(motion, value: filtering)
      .animation(motion, value: pins)
  }

  private func sectionView(_ title: String, blocks: [BlockKind], saved: [BlockKind]) -> some View {
    let closed = collapsed.contains(title)
    return VStack(alignment: .leading, spacing: 8) {
      Button {
        withAnimation(motion) {
          if closed { collapsed.remove(title) } else { collapsed.insert(title) }
        }
      } label: {
        HStack {
          Text(title).font(.subheadline.weight(.semibold))
          Spacer()
          Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
            .rotationEffect(.degrees(closed ? 0 : 90))
        }.frame(minHeight: 21).contentShape(Rectangle())
      }.buttonStyle(.plain).foregroundStyle(look.ink.opacity(0.80))
        .accessibilityValue(closed ? "Collapsed" : "Expanded")
      if !closed { items(blocks, saved: saved, rows: preferRows) }
    }
  }

  private func items(_ kinds: [BlockKind], saved: [BlockKind], rows: Bool) -> some View {
    LazyVGrid(columns: rows ? [GridItem(.flexible())] : columns, spacing: 6) {
      ForEach(kinds) { item in
        let selected = filtering && kinds.indices.contains(choice) && kinds[choice] == item
        let pinned = saved.contains(item)
        let color = theme == nil ? item.tint : item.usesDetail ? look.contrasting : accent
        Button { select(item) } label: {
          if rows {
            HStack(spacing: 9) {
              WritingSymbol(symbol: look.icon(item.symbol), tint: color, size: 28)
              VStack(alignment: .leading, spacing: 2) {
                Text(item.rawValue).font(.callout.weight(.semibold))
                Text(item.details.hint).font(.caption).foregroundStyle(.secondary)
                  .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
              }
              Spacer(minLength: 0)
              if selected { Image(systemName: "return").foregroundStyle(.secondary).font(.caption) }
            }.padding(6).contentShape(Rectangle())
          } else {
            VStack(spacing: 4) {
              WritingSymbol(symbol: look.icon(item.symbol), tint: color, size: 29)
              Text(item.shortTitle).font(.caption.weight(.medium))
                .lineLimit(1).minimumScaleFactor(0.84).allowsTightening(true)
            }.frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
          }
        }
        .buttonStyle(InsertTileStyle())
        .overlay {
          if selected || (editing && pinned) {
            RoundedRectangle(cornerRadius: look.radius * 0.64, style: .continuous)
              .strokeBorder(accent, lineWidth: 1.5).allowsHitTesting(false)
          }
        }
        .overlay(alignment: .topTrailing) {
          if editing && pinned {
            Image(systemName: "pin.fill").font(.caption2).foregroundStyle(accent).padding(4)
          }
        }
        .accessibilityLabel(item.rawValue)
        .accessibilityHint(editing ? (pinned ? "Unpin" : "Pin") : item.details.hint)
        .accessibilityAddTraits(selected || (editing && pinned) ? .isSelected : [])
        .help(item.details.hint)
        .modifier(InsertGesture(drag: drag, kind: item, enabled: !editing))
        .contextMenu {
          Button(pinned ? "Unpin \(item.rawValue)" : "Pin \(item.rawValue)",
                 systemImage: pinned ? "pin.slash" : "pin") { togglePin(item) }
        }
        .id(item)
      }
    }
  }

  private func move(_ amount: Int, count: Int) -> KeyPress.Result {
    guard count > 0 else { return .ignored }
    choice = (choice + amount + count) % count
    return .handled
  }

  private func select(_ item: BlockKind) {
    if editing { togglePin(item); return }
    searching = false
    query = ""
    insert(item)
  }

  private func togglePin(_ item: BlockKind) {
    var list = pinned
    if let index = list.firstIndex(of: item) { list.remove(at: index) }
    else { list.append(item) }
    pins = list.map(\.rawValue).joined(separator: "|")
  }
}

private extension BlockKind {
  var shortTitle: String {
    switch self {
    case .diagram: "Diagram"
    case .browser: "Research"
    case .recall: "Toggle"
    case .subheading: "Subhead"
    default: rawValue
    }
  }
  var usesDetail: Bool {
    switch self {
    case .task, .bullet, .numbered, .whiteboard, .diagram, .example, .quote, .recall, .table,
         .formula, .lab, .time, .idea, .warning, .revision, .results, .worked: true
    default: false
    }
  }
}
