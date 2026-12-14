import Foundation

@main struct ResearchDestinationCheck {
  @MainActor static func main() {
    for engine in ResearchEngine.allCases {
      let term = "C++ vs C# & x+y = ℏ?"
      let url = engine.url(for: term)!
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
      precondition(parts.scheme == "https" && parts.queryItems?.count == 1)
      precondition(parts.queryItems?.first?.value == term && parts.percentEncodedQuery?.contains("%2B") == true)
      precondition(engine.resolve("example.org/notes")?.absoluteString == "https://example.org/notes")
      precondition(engine.resolve("  mass of a proton ") == engine.url(for: "mass of a proton"))
      precondition(engine.url(for: String(repeating: "x", count: 2049)) == nil)
      for prohibited in ["","/Users/student/file","~/Notes","FILE:///tmp/study","javascript:alert('hello')",
                         "data:text/plain,hello", "mailto:hello@example.org", "first\nsecond"] {
        precondition(engine.resolve(prohibited) == nil && engine.url(for: prohibited) == nil)
      }
      precondition(engine.resolve("https://name:pass@example.com") == nil)
      precondition(!ResearchEngine.navigable(URL(string: "aether://notes")))
    }
    precondition(WorkspaceCommand.web(.google, "").shortcut == "⌥⌘B") // ⇧⌘B bookmarks lecture audio.
    let session = NotesSession()
    precondition(WorkspaceCommand.ranked("google C++", in: session).first == .web(.google, "C++"))
    precondition(WorkspaceCommand.ranked("scholar plate theory", in: session).first == .web(.scholar, "plate theory"))
    precondition(WorkspaceCommand.ranked("ask what is pressure?", in: session).first == .tutor("what is pressure?"))
    print("In-app search engines, wording, private paths and command bar routes passed.")
  }
}
