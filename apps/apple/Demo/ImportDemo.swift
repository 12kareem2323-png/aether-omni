import AppKit
import SwiftUI

@main
struct AetherImportDemo: App {
  @State private var vault: URL?
  @State private var folder = ""
  @State private var choiceError = ""

  var body: some Scene {
    WindowGroup("Aether Omni · Import") {
      VStack(alignment: .leading, spacing: 18) {
        HStack(alignment: .firstTextBaseline) {
          Text(vault?.lastPathComponent ?? "Choose a vault").font(.largeTitle)
          Spacer()
          Button(vault == nil ? "Choose folder…" : "Change vault…", action: chooseVault)
        }
        if let vault {
          HStack {
            Label(folder.isEmpty ? "Vault root" : folder, systemImage: "folder")
            Spacer()
            Button("Choose destination…") { chooseDestination(in: vault) }
          }
          let destination = folder
          ImportDestination { url in
            let result = try importDrop(
              vault: vault.path, folder: destination,
              source: url.isFileURL ? url.path : url.absoluteString,
              lecture: nil, renderedHtml: nil, recognizedText: ImageText.recognize(url))
            return
              ([result.notes.joined(separator: "\n")] + [result.indexWarning].compactMap { $0 })
              .joined(separator: "\n")
          }
          .id(vault.path + "/" + destination)
          Text("Drop a PDF, image, Craft Markdown export or web link.")
            .font(.callout).foregroundStyle(.secondary)
        }
        if !choiceError.isEmpty { Text(choiceError).foregroundStyle(.secondary) }
      }
      .padding(28).frame(minWidth: 510, idealWidth: 630, minHeight: 220)
    }
    .windowResizability(.contentSize)
  }

  @MainActor private func pickFolder(start: URL?, prompt: String) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.directoryURL = start
    panel.prompt = prompt
    return panel.runModal() == .OK ? panel.url?.resolvingSymlinksInPath().standardizedFileURL : nil
  }

  @MainActor private func chooseVault() {
    guard let picked = pickFolder(start: vault, prompt: "Open vault") else { return }
    vault = picked
    folder = ""
    choiceError = ""
  }

  @MainActor private func chooseDestination(in root: URL) {
    guard let picked = pickFolder(start: root, prompt: "Import here") else { return }
    guard picked.pathComponents.starts(with: root.pathComponents) else {
      choiceError = "Choose a folder inside this vault."
      return
    }
    folder = picked.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/")
    choiceError = ""
  }
}
