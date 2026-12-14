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

  func citation() async -> String? {
    guard !clipping, !loading, let url = current, Self.navigable(url) else { return nil }
    clipping = true
    defer { clipping = false }
    let selection = try? await web.evaluateJavaScript(
      "({title: document.title.slice(0,180), quote: window.getSelection().toString().slice(0,600)})"
    ) as? [String: String]
    guard !Task.isCancelled, current == url, web.url == url else { return nil }
    let label = [selection?["title"], web.title, title, url.host].compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? "Website"
    let pageTitle = String(label.prefix(180)).components(separatedBy:.newlines).joined(separator:" ")
      .replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"[",with:"\\[").replacingOccurrences(of:"]",with:"\\]")
    let link = "[\(pageTitle)](<\(url.absoluteString)>)"
    let excerpt = (selection?["quote"] ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
    guard !excerpt.isEmpty else { return link }
    let escaped = excerpt.reduce(into: "") { result, char in
      if "\\\u{60}*_[]<>!|#".contains(char) { result.append("\\") }
      result.append(char)
    }
    return escaped.components(separatedBy:.newlines).map { "> " + $0 }.joined(separator:"\n") + "\n\n" + link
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
  var creatingNote = false
  let insert: (String) -> Void
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @FocusState private var editing: Bool
  @State private var clipping: Task<Void, Never>?
  @State private var feedback = ""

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
    .onDisappear { clipping?.cancel() }
  }
}
