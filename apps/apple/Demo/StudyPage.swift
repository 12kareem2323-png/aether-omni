import Foundation
import SwiftUI
import UniformTypeIdentifiers
import VelinLinked
import WebKit

/// One frozen page. Editing a different note or receiving a disk notification
/// while the sheet is open cannot change what the Save button writes.
struct StudyPage: Identifiable, Sendable {
  struct Options: Equatable, Sendable {
    var links = false
    var boards = false
  }
  struct Preview: Sendable {
    let id = UUID()
    let options: Options
    let html: String
  }
  struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
  }

  let id = UUID()
  let source: String
  let note: URL
  let vault: URL
  let theme: NoteTheme
  var mayHaveBoards: Bool { source.contains("[Whiteboard](<") }

  /// Replace only board block ranges with fresh markers before passing the
  /// note to the safe Markdown renderer. It never opens files on its own.
  @MainActor func render(_ options: Options) async throws -> Preview {
    guard source.utf8.count <= 1_048_576 else { throw Failure("Export a page smaller than 1 MB.") }
    var markdown = source
    var images = [(String, Data)]()
    if options.boards && mayHaveBoards {
      let original = NSMutableString(string: source)
      let matches = MarkdownBlock.parse(source).filter {
        !$0.isCode && $0.source.trimmingCharacters(in: .whitespaces).hasPrefix("[Whiteboard](<")
      }
      guard matches.count <= 6 else { throw Failure("Include up to six boards, or turn off whiteboards.") }
      var bytes = 0
      for block in matches.reversed() {
        try Task.checkCancellation()
        guard let url = VelinBoardLink.resolve(block.source, in: vault, beside: note) else {
          throw Failure("A whiteboard is unavailable. Relink the board or export without drawings.")
        }
        let data = try autoreleasepool { try VelinLinked.exportPNG(at: url) }
        bytes += data.count
        guard bytes <= 12 * 1_024 * 1_024 else { throw Failure("The drawings exceed 12 MB. Export fewer boards.") }
        let marker = "AETHERBOARD" + UUID().uuidString
        original.replaceCharacters(in: block.range, with: marker)
        images.append((marker, data))
        await Task.yield()
      }
      markdown = original as String
    }
    try Task.checkCancellation()
    let worker = Task.detached(priority: .userInitiated) { [theme, markdown, images] () throws -> Preview in
      try Task.checkCancellation()
      var body: String
      do {
        body = try renderStudyBody(markdown: markdown, allowWebLinks: options.links)
      } catch ImportError.Failed(let detail) {
        throw Failure(detail)
      }
      for (index, entry) in images.reversed().enumerated() {
        try Task.checkCancellation()
        guard let range = body.range(of: entry.0) else {
          throw Failure("A drawing is outside the visible page. Check the Markdown before exporting.")
        }
        let tag = "<img alt=\"Whiteboard \(index + 1)\" src=\"data:image/png;base64,\(entry.1.base64EncodedString())\">"
        body.replaceSubrange(range, with: tag)
      }
      guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw Failure("This page has no visible text or drawings to export.")
      }
      return Preview(options: options, html: Self.wrap(body, theme: theme))
    }
    return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
  }

  private static func wrap(_ body: String, theme: NoteTheme) -> String {
    let d = theme.design
    func color(_ hex: UInt32) -> String { String(format: "#%06X", hex & 0xFFFFFF) }
    // Only fixed CSS and numeric theme colours enter the header. No vault,
    // filename, private title, stored author or external resources.
    return """
      <!doctype html>
      <html lang="en"><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
      <meta name="referrer" content="no-referrer">
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <title>Study notes</title>
      <style>
      :root{color-scheme:light dark;--page:\(color(d.lightPaper));--text:\(color(d.lightInk));--accent:\(color(d.lightAccent))}
      @media(prefers-color-scheme:dark){:root{--page:\(color(d.darkPaper));--text:\(color(d.darkInk));--accent:\(color(d.darkAccent))}}
      *{box-sizing:border-box}
      body{margin:0;background:var(--page);color:var(--text);font:1.04rem/1.65 system-ui,sans-serif;overflow-wrap:anywhere}
      main{max-width:45rem;margin:auto;padding:clamp(1rem,5vw,3.5rem)}
      main:before{display:block;content:"";width:3rem;height:.28rem;background:var(--accent);border-radius:1rem;margin-bottom:2rem}
      h1,h2,h3{line-height:1.2;letter-spacing:-.03em;text-wrap:balance}
      h1{font-size:clamp(1.85rem,5vw,2.6rem)}h2{margin-top:1.7em}a{color:inherit;text-decoration:underline var(--accent) 2px;text-underline-offset:3px}
      blockquote{margin:1em 0;border-inline-start:.22rem solid var(--accent);padding:.1em 1.25em}
      code,pre,th{background:color-mix(in srgb,currentColor 7%,transparent)}
      pre{padding:1rem;overflow:auto;border-radius:.7rem}code{font-size:.94em}pre code{background:none}
      img{display:block;max-width:100%;height:auto;margin:1.5em auto;border-radius:.8rem}
      table{display:block;max-width:100%;overflow:auto;border-collapse:collapse}
      td,th{padding:.5em .7em;border:1px solid color-mix(in srgb,currentColor 22%,transparent)}
      input{accent-color:var(--accent)}li:has(>input){list-style:none;margin-inline-start:-1.4em}
      @media print{:root{color-scheme:light;--page:white;--text:black}main{max-width:none;padding:0}pre{white-space:pre-wrap}}
      </style></head><body><main>
      \(body)
      </main></body></html>
      """
  }

  func save(_ preview: Preview, to destination: URL) throws {
    guard destination.isFileURL, destination.pathExtension.lowercased() == "html",
      destination.standardizedFileURL.resolvingSymlinksInPath() != note.standardizedFileURL.resolvingSymlinksInPath()
    else { throw Failure("Choose a new HTML file.") }
    try Data(preview.html.utf8).write(to: destination, options: .atomic)
  }
}

@MainActor
struct StudyPageSheet: View {
  let page: StudyPage
  @Environment(\.dismiss) private var dismiss
  @State private var options = StudyPage.Options()
  @State private var preview: StudyPage.Preview?
  @State private var error: String?
  @State private var saving = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Export Web Page", systemImage: "square.and.arrow.up").font(.title2.bold())
        Spacer()
        Text("Local preview").font(.callout).foregroundStyle(.secondary)
      }
      HStack(spacing: 24) {
        Toggle("Keep web links", isOn: $options.links)
        if page.mayHaveBoards { Toggle("Include saved whiteboards", isOn: $options.boards) }
        Spacer()
        if let preview, preview.options == options {
          Text(ByteCountFormatter.string(fromByteCount: Int64(preview.html.utf8.count), countStyle: .file))
            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
      }.disabled(saving)
      Group {
        if let preview, preview.options == options {
          StudyPageWebView(preview: preview)
        } else if error == nil {
          ProgressView("Preparing page…")
        } else {
          ContentUnavailableView("Preview unavailable", systemImage: "doc.questionmark")
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.background, in: .rect(cornerRadius: 15))
      .clipShape(.rect(cornerRadius: 15))
      .overlay(RoundedRectangle(cornerRadius: 15).stroke(.quaternary))
      if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
      Text(options.links
        ? "Review the words and linked URLs before sharing. Links open only in the saved file."
        : "Review all visible text, including pasted URLs. The file stays on your Mac until you share it.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Text("Metadata, live queries and attached files are left out.").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save HTML…") { save() }.keyboardShortcut(.defaultAction)
          .disabled(preview?.options != options || saving)
      }
    }
    .padding(22).frame(minWidth: 560, idealWidth: 740, minHeight: 400, idealHeight: 630)
    .task(id: options) { await update(options) }
  }

  private func update(_ requested: StudyPage.Options) async {
    error = nil
    preview = nil
    do {
      let item = try await page.render(requested)
      guard !Task.isCancelled, requested == options else { return }
      preview = item
    } catch {
      guard !Task.isCancelled, requested == options else { return }
      self.error = error.localizedDescription
    }
  }

  private func save() {
    guard let preview, preview.options == options, !saving else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.html]
    panel.nameFieldStringValue = "Study notes.html"
    panel.canCreateDirectories = true
    saving = true
    panel.begin { result in
      saving = false
      guard result == .OK, let url = panel.url else { return }
      do {
        try page.save(preview, to: url)
        dismiss()
        NSWorkspace.shared.activateFileViewerSelecting([url])
      } catch { self.error = error.localizedDescription }
    }
  }
}

private struct StudyPageWebView: NSViewRepresentable {
  let preview: StudyPage.Preview
  final class Coordinator: NSObject, WKNavigationDelegate {
    var shown: UUID?
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
      action.navigationType == .other && action.targetFrame?.isMainFrame == true
        && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.defaultWebpagePreferences.allowsContentJavaScript = false
    let web = WKWebView(frame: .zero, configuration: configuration)
    web.navigationDelegate = context.coordinator
    return web
  }
  func updateNSView(_ view: WKWebView, context: Context) {
    guard context.coordinator.shown != preview.id else { return }
    context.coordinator.shown = preview.id
    view.loadHTMLString(preview.html, baseURL: nil)
  }
}
