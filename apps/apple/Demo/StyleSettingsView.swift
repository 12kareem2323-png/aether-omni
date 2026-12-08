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
      Picker("Accent", selection: setting(\.accent)) {
        ForEach(VaultStyle.Accent.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Picker("Reading width", selection: setting(\.measure)) {
        ForEach(VaultStyle.Measure.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      Picker("Block spacing", selection: setting(\.spacing)) {
        ForEach(VaultStyle.Spacing.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      VStack(alignment: .leading, spacing: session.vaultStyle.spacing.points) {
        Label("Page preview", systemImage: "doc.text").font(.headline).foregroundStyle(session.vaultStyle.accent.color)
        ForEach([0.76, 0.90, 0.51], id: \.self) { fraction in
          Capsule().fill(.secondary.opacity(0.26)).frame(width: session.vaultStyle.measure.points * 0.38 * fraction, height: 4)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
      HStack {
        Text("Saved for this vault on this Mac. Wide pages keep their full width.").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Reset") { session.setVaultStyle(VaultStyle()) }.disabled(session.vaultStyle == VaultStyle())
      }
    }.padding(22).frame(width: 465).tint(session.vaultStyle.accent.color)
  }
}
