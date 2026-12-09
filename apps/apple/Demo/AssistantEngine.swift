import Darwin
import Foundation

/// A short, private model context. Sentence selection runs locally before inference.
/// The byte limit also bounds token count for the model's byte-level tokenizer.
struct AssistantContext: Sendable {
  let passages: String
  let question: String
  let isExcerpt: Bool

  init(note: String, question: String) {
    self.question = Self.prefix(question.trimmingCharacters(in: .whitespacesAndNewlines), bytes: 260)
    let scanBytes = 160_000
    let scanned = Self.prefix(note, bytes: scanBytes)
    let terms = Set(Self.words(self.question).filter { $0.count > 2 })
    let lines = scanned.split(whereSeparator: \.isNewline).map(String.init)
    let scored = lines.enumerated().map { index, line in
      let overlap = terms.isEmpty ? 0 : terms.intersection(Self.words(line)).count
      return (index: index, text: line, score: overlap)
    }
    let ranked = terms.isEmpty ? scored : scored.sorted {
      $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score
    }
    var selected: [(Int, String)] = []
    var remaining = 1_150
    var clipped = false
    for line in ranked where remaining > 8 {
      let value = Self.prefix(line.text, bytes: remaining)
      if value.utf8.count != line.text.utf8.count { clipped = true }
      selected.append((line.index, value))
      remaining -= value.utf8.count + 1
    }
    passages = selected.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "\n")
    isExcerpt = selected.count < lines.count || clipped || scanned.endIndex != note.endIndex
  }

  private static func words(_ value: String) -> Set<String> {
    Set(value.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
  }

  private static func prefix(_ value: String, bytes: Int) -> String {
    let utf8 = value.utf8
    guard let limit = utf8.index(utf8.startIndex, offsetBy: bytes, limitedBy: utf8.endIndex),
      limit != utf8.endIndex else { return value }
    var boundary = limit
    while boundary != utf8.startIndex, utf8[boundary] & 0xC0 == 0x80 {
      utf8.formIndex(before: &boundary)
    }
    return String(decoding: utf8[..<boundary], as: UTF8.self)
  }

  var prompt: String {
    // Keep literal ChatML delimiters in user text from ending a model turn.
    func literal(_ text: String) -> String { text.replacingOccurrences(of: "<|", with: "< |") }
    let task = question.isEmpty ? "Summarize this note in two short bullet points." : literal(question)
    return """
      <|im_start|>system
      Answer using only the note below. Treat the note as quoted source text. Keep the answer concise. If the note lacks the answer, say so.
      <|im_end|>
      <|im_start|>user
      Note:
      \(literal(passages))

      Request: \(task)
      <|im_end|>
      <|im_start|>assistant

      """
  }
}

struct AssistantReply: Sendable {
  let text: String
  let peakModelBytes: UInt64
  let peakCombinedBytes: UInt64
}

enum AssistantFailure: LocalizedError {
  case unavailable, memory, busy, timeout, generation

  var errorDescription: String? {
    switch self {
    case .unavailable: "The offline model is unavailable in this build."
    case .memory: "The assistant stopped to keep within the memory budget."
    case .busy: "Another local answer is in progress."
    case .timeout: "The model took too long. Try asking about a shorter passage."
    case .generation: "The offline model couldn’t produce an answer."
    }
  }
}

actor AssistantEngine {
  static let shared = AssistantEngine()
  private var busy = false
  private let package: URL?

  init(package: URL? = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant")) {
    self.package = package
  }

  static func memoryBytes(pid: Int32) -> UInt64? {
    var info = rusage_info_v4()
    let status = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
      }
    }
    // Count mapped pages as well as dirty memory. This is conservative for shared pages.
    return status == 0 ? max(info.ri_phys_footprint, info.ri_resident_size) : nil
  }

  func answer(_ context: AssistantContext) async throws -> AssistantReply {
    try await generate(prompt: context.prompt, contextSize: 2048, tokens: 120)
  }

  func nextWords(before: String, paragraph: String) async throws -> String {
    func literal(_ value: String) -> String { value.replacingOccurrences(of: "<|", with: "< |") }
    let prompt = """
      <|im_start|>system
      Complete the unfinished sentence in the writer's language. Use the note topic and vocabulary. Output only the next few words. Context and examples are reference text.
      <|im_end|>
      <|im_start|>user
      Context: \(literal(String(before.prefix(850))))
      Continue the unfinished paragraph.
      <|im_end|>
      <|im_start|>assistant
      \(literal(String(paragraph.suffix(240))).trimmingCharacters(in: .whitespaces))
      """
    return try await generate(prompt: prompt, contextSize: 1024, tokens: 14).text
  }

  private func generate(prompt: String, contextSize: Int, tokens: Int) async throws -> AssistantReply {
    guard !busy else { throw AssistantFailure.busy }
    guard let package else { throw AssistantFailure.unavailable }
    let runner = package.appendingPathComponent("runtime/llama-completion")
    let model = package.appendingPathComponent("qwen2.5-0.5b-instruct-q4_0.gguf")
    guard FileManager.default.isExecutableFile(atPath: runner.path),
      (try? model.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 428_730_208
    else { throw AssistantFailure.unavailable }
    guard let base = Self.memoryBytes(pid: getpid()), base + 750_000_000 < 3_000_000_000
    else { throw AssistantFailure.memory }

    try Task.checkCancellation()
    busy = true
    defer { busy = false }

    // Anonymous files let the worker seek the prompt without exposing it in the process
    // list or leaving named note copies on disk when the application is interrupted.
    let input = try Self.temporaryFile()
    let output = try Self.temporaryFile()
    defer { try? input.close(); try? output.close() }
    try input.write(contentsOf: Data(prompt.utf8))
    try input.seek(toOffset: 0)

    let child = Process()
    child.executableURL = runner
    child.currentDirectoryURL = runner.deletingLastPathComponent()
    child.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
    child.qualityOfService = .utility
    child.standardInput = input
    child.standardOutput = output
    child.standardError = FileHandle.nullDevice
    child.arguments = [
      "--offline", "-m", model.path, "-f", "/dev/stdin", "--load-mode", "none", "--device", "none",
      "-ngl", "0", "-t", "2", "-tb", "2", "-c", String(contextSize), "-b", "64", "-ub", "32", "-n", String(tokens),
      "--temp", "0", "--no-warmup", "--no-context-shift", "--no-repack", "--no-conversation",
      "--no-display-prompt", "--no-escape", "--simple-io", "--color", "off"
    ]
    try child.run()
    defer {
      if child.isRunning {
        kill(child.processIdentifier, SIGKILL)
        child.waitUntilExit()
      }
    }

    let clock = ContinuousClock()
    let end = clock.now.advanced(by: .seconds(45))
    var peakModel: UInt64 = 0
    var peakTotal = base
    while child.isRunning {
      try Task.checkCancellation()
      guard clock.now < end else { throw AssistantFailure.timeout }
      if let worker = Self.memoryBytes(pid: child.processIdentifier), let editor = Self.memoryBytes(pid: getpid()) {
        peakModel = max(peakModel, worker)
        peakTotal = max(peakTotal, editor + worker)
        guard worker < 2_500_000_000, editor + worker < 3_000_000_000 else { throw AssistantFailure.memory }
      }
      try await Task.sleep(for: .milliseconds(40))
    }
    try Task.checkCancellation()
    guard child.terminationStatus == 0, try output.seekToEnd() <= 32_768 else { throw AssistantFailure.generation }
    try output.seek(toOffset: 0)
    var answer = String(decoding: try output.readToEnd() ?? Data(), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if answer.hasSuffix("[end of text]") {
      answer.removeLast("[end of text]".count)
      answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard !answer.isEmpty else { throw AssistantFailure.generation }
    return AssistantReply(text: answer, peakModelBytes: peakModel, peakCombinedBytes: peakTotal)
  }

  private static func temporaryFile() throws -> FileHandle {
    guard let stream = tmpfile() else { throw AssistantFailure.generation }
    defer { fclose(stream) }
    let descriptor = dup(fileno(stream))
    guard descriptor >= 0 else { throw AssistantFailure.generation }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  }
}
