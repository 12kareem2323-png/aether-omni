import SwiftUI

struct EmblemPicker: View {
  @ObservedObject var session: NotesSession
  let target: EmblemTarget
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduced
  @FocusState private var focused: Bool
  @State private var mode = Mode.emoji
  @State private var query = ""
  @State private var emoji = PageEmblem.favourites
  @State private var selected: PageEmblem?
  @State private var tint = PageEmblem.Tint.theme
  private enum Mode: String, CaseIterable { case emoji = "Emoji", symbols = "Symbols" }

  private var look: StudioLook { session.vaultStyle.look }
  private var name: String {
    if target.folder { return target.id.lastPathComponent }
    return session.indexedNote(target.id)?.title ?? target.id.deletingPathExtension().lastPathComponent
  }
  private var results: [PageEmblem.Entry] {
    let base = mode == .emoji ? emoji : PageEmblem.symbols
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if term.isEmpty { return base }
    if PageEmblem.validEmoji(term) { return [PageEmblem.Entry(term, "Personal emoji")] }
    return base.filter { $0.matches(term) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 13) {
        EmblemMark(icon: selected, fallback: look.icon(target.folder ? "folder.fill" : "doc.text"), look: look)
          .font(.system(size: 31, weight: .medium))
          .frame(width: 61, height: 61).foregroundStyle(look.accent)
          .background(tint.color(in: look).opacity(0.14).gradient, in: look.tile(20))
          .overlay { look.tile(20).strokeBorder(.primary.opacity(0.07)) }
          .rotationEffect(.degrees(selected == nil || reduced ? 0 : -4))
          .animation(reduced ? nil : .spring(duration: 0.35, bounce: 0.3), value: selected)
        VStack(alignment: .leading, spacing: 4) {
          Text(target.folder ? "Folder icon" : "Note icon").font(.callout).foregroundStyle(.secondary)
          Text(verbatim: name).font(.system(size: 19, weight: .semibold, design: look.design)).lineLimit(2)
        }
        Spacer()
        Button("Reset") { pick(nil) }.buttonStyle(StudioActionStyle(small: true)).disabled(selected == nil)
          .help("Use your theme’s icon")
      }
      StudioTabs(items: Mode.allCases, selected: $mode, title: { $0.rawValue })
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search icons or paste an emoji", text: $query)
          .textFieldStyle(.plain).focused($focused)
          .onSubmit { if var entry = results.first?.icon { entry.tint = tint; pick(entry) } }
        if !query.isEmpty {
          Button("Clear", systemImage: "xmark.circle.fill") { query = ""; focused = true }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
        Button("Open Character Viewer", systemImage: "face.smiling") {
          mode = .emoji; query = ""; focused = true
          DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
        }.buttonStyle(.borderless).labelStyle(.iconOnly).help("Choose an emoji with the Mac Character Viewer")
      }.padding(10).background(look.paper.opacity(0.82), in: look.tile(13))
        .overlay { look.tile(13).strokeBorder(look.accent.opacity(focused ? 0.48 : 0.1)) }
      if mode == .symbols {
        HStack(spacing: 10) {
          Text("Colour").font(.callout).foregroundStyle(.secondary)
          ForEach(PageEmblem.Tint.allCases, id: \.self) { shade in
            Button {
              tint = shade
              if var selected, !selected.emoji { selected.tint = shade; pick(selected) }
            } label: {
              Circle().fill(shade.color(in: look)).frame(width: 20, height: 20)
                .padding(3).overlay { if tint == shade { Circle().strokeBorder(shade.color(in: look), lineWidth: 1.6) } }
            }.buttonStyle(.plain).accessibilityLabel(shade.rawValue)
              .accessibilityAddTraits(shade == tint ? .isSelected : []).help(shade.rawValue)
          }
        }.transition(reduced ? .identity : .opacity.combined(with: .scale(scale: 0.94)))
      }
      let choices = results
      ScrollView {
        if choices.isEmpty {
          Text("Try a different word or paste one emoji.").foregroundStyle(.secondary)
            .frame(maxWidth: .infinity).padding()
        } else {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 42, maximum: 53), spacing: 4)], spacing: 4) {
            ForEach(choices) { entry in
              EmblemSwatch(entry: entry, look: look, tint: tint, current: selected?.id == entry.id) {
                var icon = entry.icon
                if !icon.emoji { icon.tint = tint }
                pick(icon)
              }
            }
          }.padding(5)
        }
      }.id(mode.rawValue + ":" + query)
        .modifier(StudioSurface(radius: 16))
      HStack {
        Text("Saved on this Mac").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Apply icon") {
          if target.folder || session.indexedNote(target.id) != nil {
            session.emblems.set(selected, for: target.id)
          }
          dismiss()
        }.buttonStyle(StudioActionStyle(prominent: true, small: true))
          .disabled(session.emblems[target.id] == selected)
      }.buttonStyle(StudioActionStyle(small: true))
    }
    .foregroundStyle(look.ink)
    .padding(19).frame(width: 444, height: min(536, max(385, (NSScreen.main?.visibleFrame.height ?? 720) - 116)))
    .background { WorkspaceBackdrop() }
    .onAppear {
      selected = session.emblems[target.id]
      if let selected, !selected.emoji { mode = .symbols; tint = selected.tint }
      focused = true
    }
    .task {
      let all = await Task.detached(priority: .userInitiated) { PageEmblem.loadEmoji() }.value
      if !Task.isCancelled { emoji = all }
    }
  }

  private func pick(_ item: PageEmblem?) {
    withAnimation(reduced ? nil : .spring(duration: 0.3, bounce: 0.2)) { selected = item }
  }
}

private struct EmblemSwatch: View {
  let entry: PageEmblem.Entry
  let look: StudioLook
  let tint: PageEmblem.Tint
  let current: Bool
  let action: () -> Void
  @State private var over = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  var body: some View {
    Button(action: action) {
      Group {
        if entry.icon.emoji { Text(verbatim: entry.icon.value).font(.system(size: 23)) }
        else { Image(systemName: entry.icon.value).font(.system(size: 20, weight: .medium)).foregroundStyle(tint.color(in: look)) }
      }.scaleEffect(!reduced && (over || current) ? 1.14 : 1)
        .frame(maxWidth: .infinity, minHeight: 42)
        .background(look.accent.opacity(current ? 0.19 : over ? 0.10 : 0.0), in: look.tile(13))
        .overlay { if current { look.tile(13).strokeBorder(look.accent, lineWidth: 1.5) } }
        .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .onHover { over = $0 }.animation(reduced ? nil : .spring(duration: 0.21, bounce: 0.22), value: over)
      .accessibilityLabel(entry.name).accessibilityAddTraits(current ? .isSelected : [])
      .help(entry.name)
  }
}
