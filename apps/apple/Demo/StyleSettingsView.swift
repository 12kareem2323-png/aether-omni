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
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("AetherNotes.workspaceTheme") private var appearance = WorkspaceTheme.system

  var body: some View {
    let look = session.vaultStyle.look
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 10) {
        Label("Themes", systemImage: "paintpalette.fill").font(.title2.weight(.semibold))
        Spacer()
        StudioTabs(items: WorkspaceTheme.allCases, selected: $appearance, title: { $0.rawValue })
          .frame(width: 181)
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(prominent: true))
          .keyboardShortcut(.cancelAction)
      }
      HStack(alignment: .center, spacing: 12) {
        Image(systemName: look.badge).symbolRenderingMode(.hierarchical)
          .font(.system(size: 23, weight: .medium)).foregroundStyle(look.accent)
          .frame(width: 44, height: 44).background(look.accent.opacity(0.13), in: Circle())
        VStack(alignment: .leading, spacing: 5) {
          Text(look.name).font(.system(size: 23, weight: .semibold, design: look.design))
          Text(session.vault?.lastPathComponent ?? "Vault")
            .font(.callout).foregroundStyle(look.ink.opacity(0.75)).lineLimit(1)
        }.frame(maxWidth: 215, alignment: .leading)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, minHeight: 79, alignment: .leading).padding(.horizontal, 18)
      .background { ThemeIllustration(look: look).frame(maxWidth: 190).frame(maxWidth: .infinity, alignment: .trailing) }
      .background(look.paper)
      .clipShape(RoundedRectangle(cornerRadius: look.radius, style: .continuous))
      .overlay { RoundedRectangle(cornerRadius: look.radius, style: .continuous).strokeBorder(look.accent.opacity(0.23)) }
      .id(look.name).transition(reduced ? .identity : .opacity)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9) {
            ForEach(NoteTheme.allCases) { preset in
              swatch(preset).id(preset)
            }
          }.padding(2)
        }.frame(minHeight: 135, idealHeight: 260, maxHeight: 360)
          .onAppear { if let selected = look.preset { proxy.scrollTo(selected, anchor: .center) } }
      }
      DisclosureGroup("Customise this theme") {
        VStack(spacing: 10) {
          Picker("Accent", selection: setting(\.accent)) {
            ForEach(VaultStyle.Accent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented)
          Picker("Reading width", selection: setting(\.measure)) {
            ForEach(VaultStyle.Measure.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented)
          Picker("Block spacing", selection: setting(\.spacing)) {
            ForEach(VaultStyle.Spacing.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented)
        }.padding(.top, 9)
      }
      HStack {
        Text("Applies to this vault on this Mac.").font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button("Use Aether defaults") { session.setVaultStyle(VaultStyle()) }
          .buttonStyle(StudioActionStyle(small: true)).disabled(session.vaultStyle == VaultStyle())
      }
    }.padding(20).frame(minWidth: 565, idealWidth: 620, maxWidth: 710)
      .background { WorkspaceBackdrop() }
      .environment(\.noteTheme, look.preset)
      .tint(session.vaultStyle.effectiveAccent)
      .animation(reduced ? nil : .easeOut(duration: 0.24), value: look.name)
  }

  private func swatch(_ preset: NoteTheme) -> some View {
    let look = StudioLook(preset: preset)
    let selected = session.vaultStyle.theme == preset
    let shape = RoundedRectangle(cornerRadius: look.radius * 0.76, style: .continuous)
    return Button {
      var next = session.vaultStyle
      next.choose(preset)
      session.setVaultStyle(next)
    } label: {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Image(systemName: look.badge).symbolRenderingMode(.hierarchical)
            .font(.title3).frame(width: 21, height: 22).foregroundStyle(look.accent)
          Spacer()
          if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(preset.accent) }
          else if let glyph = preset.emblem { Text(glyph).font(.callout) }
        }
        Text(preset.rawValue).font(.system(size: 12.5, weight: .semibold, design: look.design))
          .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.75)
      }.padding(11).foregroundStyle(preset.ink)
        .background { PaperRuling(preset: preset) }
        .background { LinearGradient(colors: [look.contrasting.opacity(0.03), look.accent.opacity(0.15)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing) }
        .background(preset.paper).clipShape(shape)
        .overlay { shape.strokeBorder(selected ? preset.accent : preset.ink.opacity(0.13), lineWidth: selected ? 2 : 0.9) }
        .contentShape(shape)
    }.buttonStyle(.plain).accessibilityLabel("Apply \(preset.rawValue) theme")
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
