import SwiftUI
import WebKit

@MainActor
final class ResearchTab: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
  let web: WKWebView
  @Published var engine = ResearchEngine.google
  @Published var address = ""
  @Published var lastQuery = ""
  @Published var clipping = false
  private var navigationID: WKNavigation?
  @Published var title = ""
  @Published var message = ""
  @Published var loading = false
  @Published var canBack = false
  @Published var canForward = false
  @Published var current: URL?
  @Published private(set) var pageID = UUID()

  override init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    web = WKWebView(frame: .zero, configuration: config)
    super.init()
    web.allowsBackForwardNavigationGestures = true
    web.navigationDelegate = self
    web.uiDelegate = self
  }

  static func navigable(_ url: URL?) -> Bool { ResearchEngine.navigable(url) }

  func search(_ destination: ResearchDestination) {
    engine = destination.engine
    address = destination.query
    guard !address.isEmpty else { return }
    guard let url = engine.url(for: address) else {
      message = "Enter a short search query without a file path or special address."
      return
    }
    lastQuery = address
    load(url)
  }

  private func load(_ url: URL) {
    guard Self.navigable(url) else { return }
    message = ""
    current = nil
    loading = true
    navigationID = web.load(URLRequest(url: url))
    if navigationID == nil { failed(URLError(.badURL)) }
  }

  func go() {
    guard let url = engine.resolve(address) else {
      message = "Enter a search term or an http or https address."
      return
    }
    lastQuery = url == engine.url(for: address) ? address : ""
    load(url)
  }

  func stop() {
    web.stopLoading()
    navigationID = nil
    loading = false
    current = web.url
    canBack = web.canGoBack
    canForward = web.canGoForward
    if let current { address = current.absoluteString }
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
    Self.navigable(action.request.url) ? .allow : .cancel
  }
  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if action.targetFrame == nil, Self.navigable(action.request.url) { web.load(action.request) }
    return nil
  }
  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    navigationID = navigation
    pageID = UUID()
    loading = true; message = ""; current = nil
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard navigation === navigationID else { return }
    loading = false; current = web.url; address = web.url?.absoluteString ?? address
    title = [web.title, web.url?.host].compactMap { $0 }.first { !$0.isEmpty } ?? "Website"
    canBack = web.canGoBack; canForward = web.canGoForward
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    if navigation === navigationID { failed(error) }
  }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    if navigation === navigationID { failed(error) }
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    loading = false; current = nil; message = "The web page closed. Press Return in the address bar to reopen it."
  }
  private func failed(_ error: Error) {
    if (error as NSError).code == NSURLErrorCancelled { loading = false; return }
    loading = false; current = nil; message = error.localizedDescription
    canBack = web.canGoBack; canForward = web.canGoForward
  }

  func onPage(_ id: UUID, _ url: URL) -> Bool {
    !loading && id == pageID && url == current && web.url == url && Self.navigable(url)
  }

  /// All script here is constant and runs in WebKit's isolated app world.
  /// No note, query or vault path is passed to the site's JavaScript.
  func article(onlySelection: Bool) async throws -> ResearchReading.Input {
    guard let url = current, Self.navigable(url), !loading else { throw URLError(.badURL) }
    let id = pageID
    let prelude = #"""
    (() => {
      const result = {title: document.title.slice(0,180), selected:"", page:"", limited:""};
      const ignore = 'nav,header,footer,aside,form,input,textarea,select,button,script,style,template,[hidden],[aria-hidden="true"],[contenteditable],[role="navigation"],[role="dialog"]';
      const selection = window.getSelection();
      const anchor = selection && selection.anchorNode;
      const owner = anchor && (anchor.nodeType === 1 ? anchor : anchor.parentElement);
      if (owner && !owner.closest(ignore)) result.selected = selection.toString().trim().slice(0,30001);
    """#
    let article = #"""
      if (!result.selected) {
        const main = document.querySelector('article,main,[role="main"]') || document.body;
        if (!main) return result;
        const nodes = main.querySelectorAll('p,li,blockquote,dd,[role="article"],[data-sncf]');
        for (let i = 0; i < Math.min(nodes.length,1600); i++) {
          const node = nodes[i];
          if (node.closest(ignore) || node.querySelector(ignore) || node.querySelector('p,li,dd,blockquote')) continue;
          if (!node.getClientRects().length || getComputedStyle(node).visibility !== 'visible') continue;
          const line = node.innerText.trim().slice(0,90001);
          if (line.length > 12) result.page += line + '\n';
          if (result.page.length > 90000) break;
        }
        if (nodes.length > 1600 || result.page.length > 90000) result.limited = "yes";
        result.page = result.page.slice(0,90000);
      }
    """#
    let script = prelude + (onlySelection ? "" : article) + "\nreturn result; })()"
    guard let parts = try await web.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient) as? [String: String],
          onPage(id, url) else { throw URLError(.cancelled) }
    try Task.checkCancellation()
    let label = [parts["title"], web.title, title, url.host].compactMap { $0 }.first {
      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    } ?? "Website"
    let selection = parts["selected"] ?? ""
    return .init(url: url, title: label, text: selection.isEmpty ? (parts["page"] ?? "") : String(selection.prefix(30_000)),
                 selection: !selection.isEmpty, limited: !((parts["limited"] ?? "").isEmpty) || selection.count > 30_000)
  }

  func citation() async -> String? {
    guard !clipping, !loading, let url = current, Self.navigable(url) else { return nil }
    let id = pageID
    clipping = true
    defer { clipping = false }
    let source = try? await article(onlySelection: true)
    guard !Task.isCancelled, onPage(id, url) else { return nil }
    return ResearchReading.citation(title: source?.title ?? title, url: url, passage: source?.text ?? "")
  }
}

private struct BrowserSurface: NSViewRepresentable {
  let tab: ResearchTab
  func makeNSView(context: Context) -> WKWebView { tab.web }
  func updateNSView(_ view: WKWebView, context: Context) {}
}

struct ResearchShelf: View {
  @ObservedObject var tab: ResearchTab
  let close: () -> Void
  let notebook: SemanticNotebook?
  var creatingNote = false
  let insert: (String) -> Void
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @FocusState private var editing: Bool
  @State private var clipping: Task<Void, Never>?
  @State private var feedback = ""
  @State private var reading = false

  var body: some View {
    let look = StudioLook(preset: theme)
    VStack(spacing: 0) {
      HStack(spacing: 9) {
        Image(systemName: "safari.fill").foregroundStyle(look.accent)
        Text("Research").font(.system(.headline, design: look.design))
        Spacer(minLength: 5)
        Button("Back", systemImage:"chevron.left") { tab.web.goBack() }.disabled(!tab.canBack)
        Button("Forward", systemImage:"chevron.right") { tab.web.goForward() }.disabled(!tab.canForward)
        if tab.loading {
          Button("Stop loading", systemImage: "stop.fill") { tab.stop() }
        } else {
          Button("Reload page", systemImage: "arrow.clockwise") { tab.web.reload() }.disabled(tab.current == nil)
        }
        Divider().frame(height: 16)
        Button("Close research", systemImage:"xmark", action: close)
      }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(12)
      HStack(spacing: 7) {
        Menu {
          Picker("Search engine", selection: $tab.engine) {
            ForEach(ResearchEngine.allCases) { item in Label(item.rawValue, systemImage: item.symbol).tag(item) }
          }
          if !tab.lastQuery.isEmpty {
            Divider()
            Button("Search again with \(tab.engine.rawValue)") { tab.search(.init(engine: tab.engine, query: tab.lastQuery)) }
          }
        } label: { Image(systemName: tab.engine.symbol).foregroundStyle(look.accent) }
          .fixedSize().menuStyle(.borderlessButton)
          .accessibilityLabel("Search engine, " + tab.engine.rawValue).help("Search with " + tab.engine.rawValue)
        TextField("Search \(tab.engine.rawValue) or enter a URL", text: $tab.address)
          .textFieldStyle(.plain).focused($editing)
          .onSubmit { editing = false; tab.go() }
          .accessibilityLabel("Research address or search")
        if editing && !tab.address.isEmpty {
          Button("Clear address", systemImage: "xmark.circle.fill") { tab.address = ""; editing = true }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
        }
        Button("Go", systemImage:"arrow.right.circle.fill") { editing = false; tab.go() }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(look.accent)
          .disabled(tab.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.horizontal, 10).padding(.vertical, 9)
        .background(look.paper.opacity(0.8), in: look.tile(13))
        .overlay { look.tile(13).strokeBorder(look.accent.opacity(editing ? 0.58 : 0.17)) }
        .padding(.horizontal, 10).padding(.bottom, 9)
      if !tab.message.isEmpty {
        Label(tab.message, systemImage: "exclamationmark.circle").font(.callout)
          .fixedSize(horizontal: false, vertical: true).padding(9)
      }
      ZStack(alignment: .top) {
        BrowserSurface(tab: tab)
        if tab.current == nil, !tab.loading, tab.message.isEmpty {
          VStack(spacing: 12) {
            Image(systemName: "book.pages.fill").font(.system(size: 30)).foregroundStyle(look.accent)
            Text("Look something up").font(.system(size: 19, weight: .semibold, design: look.design))
            Text("Search with \(tab.engine.rawValue) or open a web address. Select a passage to save it with its source.")
              .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Only the search you submit goes to the search engine. This window uses private browsing.")
              .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
          }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(look.paper)
        }
        if tab.loading { ProgressView().controlSize(.small).padding(8).background(.regularMaterial, in: Capsule()).padding(6) }
      }.clipShape(look.tile(13)).padding(.horizontal, 7)
      HStack(spacing: 8) {
        if !feedback.isEmpty {
          Label(feedback, systemImage: "checkmark.circle").font(.caption).foregroundStyle(look.accent)
            .transition(reduceMotion ? .identity : .opacity)
        } else {
          Text(tab.current?.host ?? tab.engine.rawValue).font(.caption).foregroundStyle(.secondary)
            .lineLimit(1).truncationMode(.middle)
        }
        Spacer(minLength: 0)
        Button("Ask page", systemImage: "sparkle.magnifyingglass") { reading = true }
          .buttonStyle(StudioActionStyle(prominent: false, small: true))
          .help("Find the key passages in the page or selection on this Mac")
          .disabled(tab.current == nil || tab.loading)
          .popover(isPresented: $reading, arrowEdge: .top) {
            ResearchReader(tab: tab, notebook: notebook, creatingNote: creatingNote, close: { reading = false }) { value in
              reading = false
              insert(value)
              feedback = "Clipped"
              clipping?.cancel()
              clipping = Task {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { feedback = "" }
              }
            }
          }
        Button(creatingNote ? "Save as note" : "Clip to note", systemImage:"text.badge.plus") {
          clipping?.cancel()
          clipping = Task {
            guard let value = await tab.citation(), !Task.isCancelled else { return }
            insert(value)
            feedback = "Clipped"
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { feedback = "" }
          }
        }.buttonStyle(StudioActionStyle(prominent: true, small: true))
          .disabled(tab.current == nil || tab.loading || tab.clipping)
          .help("Save a selection with its source, or the page link on its own")
      }.padding(10).animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: feedback)
    }
    .background(.regularMaterial)
    .onAppear { if tab.address.isEmpty { editing = true } }
    .onChange(of: tab.pageID) { _, _ in reading = false; feedback = "" }
    .onDisappear { clipping?.cancel() }
  }
}
