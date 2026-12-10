import SwiftUI
import WebKit

@MainActor
final class ResearchTab: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
  let web: WKWebView
  @Published var address = ""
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

  static func navigable(_ url: URL?) -> Bool {
    guard let url, ["https","http"].contains(url.scheme?.lowercased() ?? ""),
          let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return false }
    return true
  }

  func go() {
    let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return }
    let url: URL?
    if value.contains("://") { url = URL(string: value) }
    else if value.contains("."), !value.contains(where: \.isWhitespace) { url = URL(string: "https://" + value) }
    else {
      var search = URLComponents(string: "https://duckduckgo.com/")
      search?.queryItems = [URLQueryItem(name: "q", value: value)]
      url = search?.url
    }
    guard Self.navigable(url), let url else { message = "Enter a website address or search term."; return }
    web.load(URLRequest(url: url))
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
    loading = true; message = ""; current = nil
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    loading = false; current = web.url; address = web.url?.absoluteString ?? address
    title = [web.title, web.url?.host].compactMap { $0 }.first { !$0.isEmpty } ?? "Website"
    canBack = web.canGoBack; canForward = web.canGoForward
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    loading = false; current = nil; message = "The web page closed. Press Return in the address bar to reopen it."
  }
  private func failed(_ error: Error) {
    guard (error as NSError).code != NSURLErrorCancelled else { return }
    loading = false; current = nil; message = error.localizedDescription
    canBack = web.canGoBack; canForward = web.canGoForward
  }

  func citation() async -> String? {
    guard let url = current, Self.navigable(url) else { return nil }
    let selection = try? await web.evaluateJavaScript(
      "({title: document.title.slice(0,180), quote: window.getSelection().toString().slice(0,600)})"
    ) as? [String: String]
    guard current == url, web.url == url else { return nil }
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
  let insert: (String) -> Void
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Label("Research", systemImage: "safari").font(.headline)
        Spacer()
        if tab.loading { ProgressView().controlSize(.small) }
        Button("Close research", systemImage:"xmark", action:close).labelStyle(.iconOnly)
      }.padding(10)
      HStack(spacing: 6) {
        Button("Back", systemImage:"chevron.left") { tab.web.goBack() }.disabled(!tab.canBack)
        Button("Forward", systemImage:"chevron.right") { tab.web.goForward() }.disabled(!tab.canForward)
        TextField("Search or enter a URL",text:$tab.address).textFieldStyle(.roundedBorder).onSubmit(tab.go)
        Button("Go",systemImage:"arrow.right.circle",action:tab.go)
      }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.horizontal,10).padding(.bottom,8)
      Divider()
      if !tab.message.isEmpty { Text(tab.message).font(.caption).padding(8) }
      ZStack {
        BrowserSurface(tab: tab)
        if tab.current == nil, !tab.loading, tab.message.isEmpty {
          ContentUnavailableView("Research beside your note", systemImage:"safari", description: Text("Open a website, then clip a passage or save its link."))
            .allowsHitTesting(false)
        }
      }
      Divider()
      Button("Clip to note",systemImage:"text.badge.plus") {
        Task { if let value = await tab.citation() { insert(value) } }
      }.disabled(tab.current == nil).help("Insert the selected passage and its source, or just the page link")
        .padding(9).frame(maxWidth:.infinity,alignment:.trailing)
    }.background(.regularMaterial)
  }
}
