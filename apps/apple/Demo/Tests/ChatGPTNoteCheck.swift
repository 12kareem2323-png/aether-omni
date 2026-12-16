import Foundation

@main struct ChatGPTNoteCheck {
  @MainActor static func wait(_ condition: () -> Bool) async throws {
    for _ in 0..<500 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(20))
    }
    preconditionFailure("No response from local protocol fixture")
  }

  @MainActor static func main() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    let vault = root.appendingPathComponent("Private folder", isDirectory: true)
    try fm.createDirectory(at: vault, withIntermediateDirectories: true)
    let alpha = vault.appendingPathComponent("One.md")
    let beta = vault.appendingPathComponent("Two.md")
    let metadata = """
    ---
    class: Private class
    ---
    # Light
    White light splits into colours.
    <!-- Hidden line
    Secret student ID -->
    ![[Private record.pdf]]
    ![diagram](_assets/picture.jpg)
    [For revision](https://example.org/private)
    [[Hidden folder/Tests|Refraction]]
    """
    try metadata.write(to: alpha, atomically: true, encoding: .utf8)
    try String(repeating: "🌊 Wavelengths and frequencies.\n", count: 800).write(to: beta, atomically: true, encoding: .utf8)
    try "Only in the third note".write(to: vault.appendingPathComponent("Three.md"), atomically: true, encoding: .utf8)
    let pages = try NoteFiles.catalog(vault).notes
    let notes = ["One.md", "Two.md"].map { name in pages.first { $0.url.lastPathComponent == name }! }
    let session = NotesSession()
    precondition(WorkspaceCommand.ranked("ask chatgpt", in: session) == [.chatStudy])
    let check = try await StudyPacket.review(question: "Explain in simple terms.", pages: notes, in: vault)
    precondition(check.count == 2 && check.shortened && check.text.utf8.count <= StudyPacket.maxBytes)
    for excluded in ["Hidden line", "Private", "Secret", "picture.jpg", "https:", "Hidden folder",
                     "Only in the third note", "One.md", "\u{fffd}"] { precondition(!check.text.contains(excluded)) }
    for word in ["Note 1", "Refraction", "Light", "Note 2", "🌊"] { precondition(check.text.contains(word)) }
    let plain = try await StudyPacket.review(question: "  Question! ", pages: [], in: vault)
    precondition(plain.text == "Question!")
    do { _ = try await StudyPacket.review(question: "Check", pages: notes+notes, in: vault); preconditionFailure() }
    catch StudyPacket.Issue.tooMany {}
    do { _ = try StudyPacket.cleaned("---\r\npassword: secret\r\n"); preconditionFailure() }
    catch StudyPacket.Issue.incomplete {}
    try "Different version of the page".write(to: alpha, atomically: true, encoding: .utf8)
    do { _ = try await StudyPacket.review(question: "Check", pages: notes, in: vault); preconditionFailure() }
    catch NoteFileError.changed {}
    precondition(!StudyPacket.draft("![[linked.pdf]]\n<danger>").contains("[["))
    // The fixture speaks the same line-based protocol. No sign-in, provider
    // account, network connection, Codex installation or API key is required.
    let client = root.appendingPathComponent("fake-server")
    // Resolve the SDK interpreter on the build host. Launching /usr/bin/python3
    // under Rosetta can send the translated process through an arm64-only xcrun.
    let interpreter = CommandLine.arguments.dropFirst().first ?? "/usr/bin/python3"
    try fm.createSymbolicLink(atPath: client.path + ".python", withDestinationPath: interpreter)
    try """
    #!/bin/sh
    exec "$0.python" "$0.py" "$@"
    """.write(to: client, atomically: true, encoding: .utf8)
    let stub = #"""
    import os, sys, json
    def emit(item):
        print(json.dumps(item), flush=True)
    for line in sys.stdin:
        data = json.loads(line)
        method = data.get("method")
        if not method or "id" not in data:
            continue
        ident = data["id"]
        p = data["params"]
        home = os.environ["CODEX_HOME"]
        def reply(result):
            emit({"id":ident, "result":result})
        def event(name, **fields):
            emit({"method":name, "params":{"threadId":"session", **fields}})
        if method == "initialize":
            assert "features.shell_tool=false" in sys.argv and "web_search=\"disabled\"" in sys.argv
            reply({})
        elif method == "account/read":
            reply({"account":{"type":"chatgpt"}})
        elif method == "thread/start":
            assert p["ephemeral"] and p["sandbox"] == "read-only" and "question" not in p
            reply({"thread":{"id":"session"}, "modelProvider":"openai", "approvalPolicy":"never",
                   "sandbox":{"type":"readOnly","networkAccess":home.endswith("refuse")},"cwd":p["cwd"]})
        elif method == "turn/start":
            content = p["input"][0]["text"]
            with open(os.path.join(home, "sent"), "w", encoding="utf8") as f:
                f.write(content)
            reply({"turn":{"id":"one"}})
            emit({"id":19, "method":"item/tool/call","params":{}})
            denial = json.loads(sys.stdin.readline())
            assert denial.get("error",{}).get("code") == -32601
            emit({"method":"item/agentMessage/delta","params":{"threadId":"other","itemId":"o","delta":"other answer"}})
            event("item/agentMessage/delta", itemId="a", delta="Re")
            event("item/completed", item={"type":"agentMessage","id":"a","text":"Refraction"})
            event("turn/completed", turn={"status":"completed"})
    """#
    try stub.write(to: client.appendingPathExtension("py"), atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: client.path)
    for shouldSend in [false, true] {
      let home = root.appendingPathComponent(shouldSend ? "pass" : "refuse", isDirectory: true)
      let sent = home.appendingPathComponent("sent")
      let bridge = ChatGPTConnection()
      bridge.start(executable: client, directory: home)
      defer { bridge.stop() }
      try await wait { bridge.connected }
      precondition(!fm.fileExists(atPath: sent.path))
      let approved = check.text.replacingOccurrences(of: "colours", with: "[redacted]")
      bridge.ask(approved)
      try await wait { !bridge.pending }
      if shouldSend {
        let actual = try String(contentsOf: sent, encoding: .utf8)
        precondition(bridge.finished && bridge.answer == "Refraction" && actual == approved)
      } else {
        precondition(!bridge.finished && !fm.fileExists(atPath: sent.path) && bridge.status.contains("No text"))
      }
    }
    print("Reviewed study excerpts, edited-only handoff, session policy refusal, tool denial and answer streaming passed offline.")
  }
}
