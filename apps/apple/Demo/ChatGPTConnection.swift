import SwiftUI
import AppKit

/// The official Codex app-server owns OAuth, the callback and credentials.
@MainActor
final class ChatGPTConnection: ObservableObject {
  @Published private(set) var status = "Not connected"
  @Published private(set) var connected = false
  @Published private(set) var ready = false
  @Published private(set) var pending = false
  @Published private(set) var answer = ""
  private var server: Process?
  private var input: FileHandle?
  private var reader: Task<Void, Never>?
  private var loginID: String?
  private var requestID = 0
  private var requests: [Int: String] = [:]
  private var thread: String?
  private var outgoing: String?
  private var workFolder: URL?

  func start() {
    guard server == nil else { return }
    let paths = ["/usr/local/bin/codex", "/opt/homebrew/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"]
    guard let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
      status = "Install the Codex CLI to connect ChatGPT."
      return
    }
    do {
      let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true).appendingPathComponent("Aether Omni/ChatGPT", isDirectory: true)
      let workspace = root.appendingPathComponent("Session", isDirectory: true)
      try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let process = Process(), writer = Pipe(), output = Pipe()
      process.executableURL = URL(fileURLWithPath: path)
      process.arguments = ["app-server", "-c", "cli_auth_credentials_store=\"keyring\"", "-c", "features.shell_tool=false"]
      process.currentDirectoryURL = workspace
      process.environment = ["HOME": NSHomeDirectory(), "CODEX_HOME": root.path, "PATH": "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin", "TMPDIR": NSTemporaryDirectory()]
      process.standardInput = writer
      process.standardOutput = output
      process.standardError = FileHandle.nullDevice
      try process.run()
      server = process; workFolder = workspace; input = writer.fileHandleForWriting
      reader = Task { [weak self] in
        do {
          for try await line in output.fileHandleForReading.bytes.lines {
            guard !Task.isCancelled, let self, self.server === process else { return }
            if let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] { receive(message) }
          }
        } catch {}
        if let self, self.server === process { stop(); status = "Connection closed. Reopen Settings to retry." }
      }
      send("initialize", ["clientInfo": ["name": "aether_omni", "title": "Aether Omni", "version": "0.9.2"]])
    } catch { status = "Could not start Codex. " + error.localizedDescription }
  }

  private func send(_ method: String, _ params: [String: Any]) {
    requestID += 1
    requests[requestID] = method
    write(["method": method, "params": params, "id": requestID])
  }
  private func write(_ value: [String: Any]) {
    guard let input, var data = try? JSONSerialization.data(withJSONObject: value) else { return }
    data.append(10)
    do { try input.write(contentsOf: data) } catch { status = "Could not reach Codex."; pending = false }
  }
  func connect() { pending = true; status = "Opening sign-in…"; send("account/login/start", ["type": "chatgpt"]) }
  func disconnect() { pending = true; send("account/logout", [:]) }
  func cancelLogin() { if let loginID { send("account/login/cancel", ["loginId": loginID]) } }
  func ask(_ question: String) {
    guard connected, !pending, let workFolder, !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    pending = true; answer = ""; outgoing = String(question.prefix(4000))
    send("thread/start", ["cwd": workFolder.path, "ephemeral": true, "sandbox": "read-only",
                           "approvalPolicy": "never", "developerInstructions": "Answer the user's question as a study assistant. Do not use tools or read files."])
  }
  private func receive(_ message: [String: Any]) {
    let result = message["result"] as? [String: Any] ?? [:]
    let params = message["params"] as? [String: Any] ?? [:]
    if let id = message["id"] as? Int, let method = requests.removeValue(forKey: id) {
      if let error = message["error"] as? [String: Any] {
        status = error["message"] as? String ?? "Codex could not complete the request."
        pending = false; outgoing = nil; return
      }
      switch method {
      case "initialize":
        write(["method": "initialized", "params": [:]])
        send("account/read", ["refreshToken": false])
      case "account/read":
        let account = result["account"] as? [String: Any]
        connected = account?["type"] as? String == "chatgpt"
        ready = true; pending = false; status = connected ? "ChatGPT connected" : "Not connected"
      case "account/login/start":
        guard let value = result["authUrl"] as? String, let url = URL(string: value),
              url.scheme == "https", let host = url.host,
              ["auth.openai.com","chatgpt.com","auth0.openai.com"].contains(host) else {
          pending = false; status = "Codex did not return an OpenAI sign-in address."; return
        }
        loginID = result["loginId"] as? String
        if NSWorkspace.shared.open(url) { status = "Finish signing in in your browser." }
        else { cancelLogin(); status = "Could not open the sign-in page." }
      case "account/login/cancel", "account/logout":
        loginID = nil; answer = ""; send("account/read", ["refreshToken": false])
      case "thread/start":
        guard let id = (result["thread"] as? [String: Any])?["id"] as? String, let outgoing else {
          pending = false; status = "Could not start a question."; return
        }
        thread = id; self.outgoing = nil
        send("turn/start", ["threadId": id, "input": [["type":"text","text":outgoing]]])
      default: break
      }
    } else if let method = message["method"] as? String {
      switch method {
      case "account/login/completed":
        loginID = nil; pending = false
        if params["success"] as? Bool == true { send("account/read", ["refreshToken": false]) }
        else { status = "Sign-in was cancelled or did not complete." }
      case "item/agentMessage/delta" where params["threadId"] as? String == thread:
        if let delta = params["delta"] as? String { answer += delta }
      case "turn/completed" where params["threadId"] as? String == thread:
        pending = false
        let turn = params["turn"] as? [String: Any]
        if turn?["status"] as? String == "failed" { status = "ChatGPT could not finish this answer." }
        else { status = "ChatGPT connected" }
      default: break
      }
    }
  }

  func stop() {
    reader?.cancel(); reader = nil
    try? input?.close(); input = nil
    if let server, server.isRunning { server.terminate() }
    server = nil; thread = nil; loginID = nil; outgoing = nil; requests = [:]
    pending = false; ready = false; connected = false
  }
}

struct ChatGPTPreferences: View {
  @StateObject private var account = ChatGPTConnection()
  @State private var question = ""
  var body: some View {
    Form {
      Section("ChatGPT account") {
        Text(account.status)
        if account.connected {
          Button("Disconnect ChatGPT") { account.disconnect() }.disabled(account.pending)
        } else if account.pending {
          Button("Cancel sign-in") { account.cancelLogin() }
        } else {
          Button("Connect with ChatGPT…") { account.connect() }.disabled(!account.ready)
          if !account.ready { Link("Codex installation guide", destination: URL(string:"https://developers.openai.com/codex/cli/")!) }
        }
      }
      if account.connected {
        Section("Ask ChatGPT") {
          TextField("Question to send", text: $question, axis: .vertical).lineLimit(2...5)
          Button("Send question to ChatGPT") { account.ask(question) }.disabled(account.pending || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          if !account.answer.isEmpty { Text(account.answer).textSelection(.enabled) }
        }
      }
      Text("Writing suggestions run on this Mac. Only a question you send here goes to ChatGPT.")
        .font(.caption).foregroundStyle(.secondary)
    }.formStyle(.grouped).onAppear { account.start() }.onDisappear { account.stop() }
  }
}
