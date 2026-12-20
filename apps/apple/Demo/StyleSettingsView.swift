import SwiftUI

extension VaultStyle.Accent {
  var color: Color {
    switch self {
    case .system: .accentColor
    case .indigo: .indigo
    case .teal: .teal
    case .orange: .orange
    case .rose: .pink
    }
  }
}

struct StyleSettingsView: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  private func setting<T>(_ key: WritableKeyPath<VaultStyle, T>) -> Binding<T> {
    Binding(get: { session.vaultStyle[keyPath: key] }, set: { value in
      var style = session.vaultStyle
      style[keyPath: key] = value
      session.setVaultStyle(style)
    })
  }
  @Environment(\.notebookReduceMotion) private var reduced
  @AppStorage("AetherNotes.workspaceTheme") private var appearance = WorkspaceTheme.style

  @State private var collection: NoteTheme.Collection?
  @State private var search = ""
  @State private var original: VaultStyle?
  @State private var expanded = false
  @AppStorage("AetherNotes.paperRuling") private var showRuling = true

  private func select(_ theme: NoteTheme) {
    var choice = session.vaultStyle
    choice.choose(theme)
    session.setVaultStyle(choice)
  }

  var body: some View {
    let look = session.vaultStyle.look
    let choices = NoteTheme.matching(search, in: collection)
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Label("Themes", systemImage: "paintpalette.fill").font(.title2.weight(.semibold))
        Spacer()
        StudioTabs(items: WorkspaceTheme.allCases, selected: $appearance, title: { $0.rawValue })
          .frame(width: 246)
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(prominent: true))
          .keyboardShortcut(.cancelAction)
      }
      ThemeStrip(look: look, customStyle: session.vaultStyle)
        .id(look.name).transition(reduced ? .identity : .opacity.combined(with: .scale(scale: 0.985)))
      HStack(spacing: 11) {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField("Name, typeface or paper", text: $search)
            .textFieldStyle(.plain).onSubmit { if let first = choices.first { select(first) } }
          if !search.isEmpty {
            Button("Clear theme search", systemImage: "xmark.circle.fill") { search = "" }
              .labelStyle(.iconOnly).buttonStyle(.plain)
          }
        }.padding(.horizontal, 12).padding(.vertical, 7).background(.primary.opacity(0.07), in: look.tile(15))
        Picker("Collection", selection: $collection) {
          Text("All collections").tag(NoteTheme.Collection?.none)
          ForEach(NoteTheme.Collection.allCases) { value in
            Text(value.rawValue).tag(Optional(value))
          }
        }.labelsHidden().frame(width: 138)
        Text("\(choices.count) / \(NoteTheme.allCases.count)").font(.callout.monospacedDigit())
          .foregroundStyle(.secondary).frame(minWidth: 52)
      }
      ScrollViewReader { proxy in
        ScrollView {
          if choices.isEmpty {
            VStack(spacing: 15) {
              Text("No themes match this search.").foregroundStyle(.secondary)
              Button("Show all themes") { search = ""; collection = nil }.buttonStyle(StudioActionStyle(small: true))
            }.frame(maxWidth: .infinity).padding(.top, 44)
          } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
              ForEach(choices) { preset in
                ThemeButton(theme: preset, selected: session.vaultStyle.theme == preset) { select(preset) }.id(preset)
              }
            }.padding(4)
          }
        }
        .frame(minHeight: 134, idealHeight: expanded ? 185 : 295, maxHeight: expanded ? 206 : 318)
        .onAppear { if let selected = look.preset { proxy.scrollTo(selected, anchor: .center) } }
        .onChange(of: choices) { _, new in
          if let first = new.first { proxy.scrollTo(first, anchor: .top) }
        }
      }
      DisclosureGroup("Customise this theme", isExpanded: $expanded) {
        VStack(spacing: 8) {
          Picker("Accent", selection: setting(\.accent)) {
            ForEach(VaultStyle.Accent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented)
          Picker("Note font", selection: setting(\.face)) {
            Text("Theme").tag(PageTypeface?.none)
            ForEach(PageTypeface.allCases.filter { $0 != .vault }, id: \.self) { face in
              Text(face.rawValue).tag(Optional(face))
            }
          }.pickerStyle(.segmented)
          Picker("Reading width", selection: setting(\.measure)) {
            ForEach(VaultStyle.Measure.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented)
          Picker("Block spacing", selection: setting(\.spacing)) {
            ForEach(VaultStyle.Spacing.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented)
          Toggle("Show paper patterns in notes", isOn: $showRuling).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.top, 7)
      }
      HStack {
        Text("For \(session.vault?.lastPathComponent ?? "this vault") on this Mac")
          .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        Spacer()
        if let original, original != session.vaultStyle {
          Button("Revert") { session.setVaultStyle(original) }
            .buttonStyle(StudioActionStyle(small: true)).help("Restore the style from when the gallery opened")
        }
        Button("Use Aether defaults") { session.setVaultStyle(VaultStyle()) }
          .buttonStyle(StudioActionStyle(small: true)).disabled(session.vaultStyle == VaultStyle())
      }
    }
    .padding(20).frame(minWidth: 568, idealWidth: 642, maxWidth: 724)
    .background { WorkspaceBackdrop() }
    .environment(\.noteTheme, look.preset)
    .preferredColorScheme(appearance.scheme(for: session.vaultStyle.theme))
    .tint(session.vaultStyle.effectiveAccent)
    .animation(reduced ? nil : .easeInOut(duration: 0.19), value: look.name)
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: collection)
    .onAppear { if original == nil { original = session.vaultStyle } }
  }
}
