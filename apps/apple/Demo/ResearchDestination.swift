import Foundation

/// Searches are local until a user submits a term to the selected provider.
/// Never include a note title, selected text, file path or previous question
/// implicitly. A URL typed in the address bar is a separate, explicit action.
enum ResearchEngine: String, CaseIterable, Identifiable, Sendable {
  case google = "Google", scholar = "Google Scholar", duck = "DuckDuckGo", wikipedia = "Wikipedia"
  var id: Self { self }
  var symbol: String {
    switch self {
    case .google: "globe"
    case .scholar: "graduationcap"
    case .duck: "magnifyingglass"
    case .wikipedia: "book"
    }
  }
  static func navigable(_ url: URL?) -> Bool {
    guard let url, ["https","http"].contains(url.scheme?.lowercased() ?? ""),
          let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return false }
    return true
  }
  func url(for input: String) -> URL? {
    let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty, term.utf8.count <= 2048,
          !term.hasPrefix("/"), !term.hasPrefix("~/"),
          !term.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
          !["data:", "javascript:", "mailto:", "file:", "about:", "blob:"].contains(where: term.lowercased().hasPrefix)
    else { return nil }
    let base: String
    switch self {
    case .google: base = "https://www.google.com/search"
    case .scholar: base = "https://scholar.google.com/scholar"
    case .duck: base = "https://duckduckgo.com/"
    case .wikipedia: base = "https://en.wikipedia.org/w/index.php"
    }
    var parts = URLComponents(string: base)
    parts?.queryItems = [URLQueryItem(name: self == .wikipedia ? "search" : "q", value: term)]
    // Most search engines treat an unescaped plus as a space. Preserve C++,
    // charge signs and maths expressions exactly.
    let escaped = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    parts?.percentEncodedQuery = escaped
    return parts?.url
  }

  func resolve(_ address: String) -> URL? {
    let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
    let lower = value.lowercased()
    if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
      let url = URL(string: value)
      return Self.navigable(url) ? url : nil
    }
    guard !value.hasPrefix("/"), !value.hasPrefix("~/"), !value.contains("://"),
          !["data:", "javascript:", "mailto:", "file:", "about:", "blob:"].contains(where: lower.hasPrefix)
    else { return nil }
    if !value.contains(where: \.isWhitespace), let host = value.split(separator: "/").first,
       host.contains("."), host.last?.isLetter == true || host.first?.isLetter == true,
       let url = URL(string: "https://" + value) {
      return Self.navigable(url) ? url : nil
    }
    return url(for: value)
  }
}

struct ResearchDestination: Identifiable, Equatable, Sendable {
  let engine: ResearchEngine
  let query: String
  var id: String { engine.rawValue + "\n" + query }
}
