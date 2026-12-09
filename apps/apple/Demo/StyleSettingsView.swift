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
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Label("Style Settings", systemImage: "paintpalette").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text(session.vault?.lastPathComponent ?? "Vault").foregroundStyle(.secondary)
      ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
          ForEach(NoteTheme.allCases) { preset in
            let selected = session.vaultStyle.theme == preset
            Button {
              var next = session.vaultStyle
              next.choose(preset)
              session.setVaultStyle(next)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                HStack {
                  Text(preset.emblem ?? "Aa").font(.system(.title2, design: preset.typeface.design, weight: .medium))
                  Spacer()
                  if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(preset.accent) }
                }
                Text(preset.rawValue).font(.caption.weight(.medium)).lineLimit(1)
              }
              .padding(9).foregroundStyle(preset.ink).background { PaperRuling(preset: preset) }
              .background(preset.paper).clipShape(RoundedRectangle(cornerRadius: 9))
              .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? preset.accent : preset.ink.opacity(0.19), lineWidth: selected ? 2 : 1) }
              .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Apply \(preset.rawValue) theme")
              .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }.padding(2)
      }.frame(height: 310)
      Picker("Accent", selection: setting(\.accent)) {
        ForEach(VaultStyle.Accent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Picker("Reading width", selection: setting(\.measure)) {
        ForEach(VaultStyle.Measure.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Picker("Block spacing", selection: setting(\.spacing)) {
        ForEach(VaultStyle.Spacing.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      HStack {
        Text("Saved for this vault on this Mac. Wide pages keep their full width.").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Reset") { session.setVaultStyle(VaultStyle()) }.disabled(session.vaultStyle == VaultStyle())
      }
    }.padding(22).frame(width: 510).tint(session.vaultStyle.effectiveAccent)
  }
}
