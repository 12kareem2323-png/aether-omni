import CryptoKit
import Foundation

@main struct EvidenceCheck {
  static func main() throws {
    let vault = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    let assets = vault.appendingPathComponent("_assets")
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: vault) }

    let page = vault.appendingPathComponent("Measure.md")
    let intro = "# Tutorial 🔎\r\n\r\n"
    func note(_ body: String, at offset: Int, find: String) throws -> StudySource {
      let value = intro + body
      try Data(value.utf8).write(to: page, options: .atomic)
      var item = StudySource(page: page, stamp: CatalogFileStamp(page)!, title: "Measure", path: "Measure.md",
        excerpt: "This is a formatted preview only.", offset: offset, lesson: nil, semantic: false, lookup: find)
      item.evidence = try StudyEvidence.note(item, text: value, in: vault)
      return item
    }
    let passage = "The **force** is –3.20 kN at the Café support."
    let exact = try note(passage, at: intro.utf16.count, find: "cafe")
    let copy = try exact.citation(in: vault)
    precondition(copy.utf8.elementsEqual((passage + "\n\n— Measure.md · Line 3").utf8))
    let paragraph = try note("Introduction\r\n\r\n" + passage, at: intro.utf16.count, find: "force")
    precondition(paragraph.evidence == nil)
    do { _ = try exact.citation(in: vault); fatalError("Exposed a stale note") } catch NoteFileError.changed {}
    let unmatched = try note("**force**\n", at: intro.utf16.count, find: "a force")
    precondition(unmatched.evidence == nil)
    let repeated = try note("Large ensembles are expensive.\r\nAn ensemble of five models.\r\n",
                            at: intro.utf16.count, find: "ensemble")
    precondition(repeated.evidence?.text == "An ensemble of five models." && repeated.evidence?.locator == "Line 4")
    let misleading = try note("A horseshoe can reinforce a hoof.\nThe applied force is 36 N.",
                              at: intro.utf16.count, find: "force")
    precondition(misleading.evidence?.text == "The applied force is 36 N.")
    let unsupported = try note("The instructions require reinforcement.", at: intro.utf16.count, find: "force")
    precondition(unsupported.evidence == nil)
    let invalidOffset = try note(passage, at: 12, find: "support")
    precondition(invalidOffset.evidence == nil, "Accepted the middle of a UTF-16 surrogate pair")
    let padding = String(repeating: "a ", count: 78)
    let left = try note("−19.815 " + padding + "support", at: intro.utf16.count, find: "support")
    precondition(left.evidence?.text == padding + "support")
    let right = try note("Force " + String(repeating: "a ", count: 255) + "−19.815 N",
                         at: intro.utf16.count, find: "Force")
    precondition(right.evidence?.text.contains("−19") == false)
    let oversized = try note(String(repeating: "0", count: 560) + "123", at: intro.utf16.count, find: "123")
    precondition(oversized.evidence == nil)

    let prefix = "[Original PDF](_assets/original.pdf)\n\n"
    let value = intro + prefix + passage + "\n"
    let data = Data("%PDF-test-sentinel".utf8)
    let pdf = assets.appendingPathComponent("original.pdf")
    let index = assets.appendingPathComponent("page-map.json")
    func hash(_ bytes: Data) -> String {
      SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
    let first = (intro + prefix).utf8.count
    func map(_ spans: [[String: Any]]) throws {
      let info: [String: Any] = ["version": 1, "note_sha256": hash(Data(value.utf8)),
        "original_sha256": hash(data), "pages": spans]
      try JSONSerialization.data(withJSONObject: info).write(to: index, options: .atomic)
    }
    try data.write(to: pdf)
    let span: [String: Any] = ["page": 7, "start": first, "end": first + passage.utf8.count, "ocr": true]
    let offset = (intro + prefix).utf16.count
    try map([span])
    let pdfHit = try note(prefix + passage + "\n", at: offset, find: "force")
    let linked = try pdfHit.citation(in: vault)
    precondition(linked.hasPrefix(passage) && linked.hasSuffix("OCR · verify on PDF p. 7 · Line 5"))
    try Data("%PDF-other-sentinel".utf8).write(to: pdf, options: .atomic)
    do { _ = try pdfHit.citation(in: vault); fatalError("Cited a replaced PDF") } catch NoteFileError.changed {}
    let stale = try note(prefix + passage + "\n", at: offset, find: "force")
    precondition(stale.evidence == nil)
    try data.write(to: pdf)
    try map([span, span])
    let badMap = try note(prefix + passage + "\n", at: offset, find: "force")
    precondition(badMap.evidence == nil)

    let folder = LectureFiles(note: page)
    var doc = LectureDocument()
    doc.transcript = [.init(start: 113, text: "Test at 9.81 m/s²."), .init(start: 115, text: "Second sentence.")]
    doc.script = "Zero the gauge.\r\nSet the dial.\nZero the gauge."
    try folder.save(doc)
    func segment(_ term: String, at time: Double? = nil) throws -> StudyEvidence? {
      let checkpoint = try folder.file("session.json", for: doc.id)
      let match = ClassMatch(page: page, title: "Class", lecture: doc.id,
        date: Date(timeIntervalSince1970: 0), kind: time == nil ? .script : .recording,
        excerpt: "Search results can join text.", query: term, seconds: time, stamp: CatalogFileStamp(checkpoint)!)
      return try StudyEvidence.lecture(match, in: vault)
    }
    let spoken = try segment("9.81", at: 113)
    precondition(spoken?.text == "Test at 9.81 m/s²." && spoken?.locator.contains("1:53") == true)
    let refused = try [segment("9.81", at: 115), segment("m/s². Second", at: 113), segment("Zero")]
    precondition(refused.allSatisfy { $0 == nil })
    let script = try segment("dial")
    precondition(script?.locator.contains("line 2") == true && script?.text == "Set the dial.")

    let context = "The reading is 9.81 m/s². Voltage: −1.20 V. The mass was 4 kg. Set the dial."
    let safe = ["At 9.81 m/s².", "The dial reads −1.20 V.", "“Set the dial.”", "The mass is 4 kg."]
    let altered = ["9.8 m/s²", "Use 9.81 m/s", "−1.20 kV", "1.20 V", "“Set your dial.”", "4 g",
                   "4 mg", "4 lb", "“Set the dial.", "www.example.org", "[1]", "4", "4%", "4 kg/m³"]
    for valid in safe { precondition(StudyClaimCheck.accepts(valid, context: context), valid) }
    for invalid in altered { precondition(!StudyClaimCheck.accepts(invalid, context: context), invalid) }
    for source in ["35 N·m", "16 kN⋅m", "2 N mm", "−3 kN m", "1/2 kg", "12 kg/m³", "2 m/s⁻²", "0.01\u{202f}µF"] {
      precondition(StudyClaimCheck.accepts(source, context: source), source)
    }
    for pair in [("35 N", "35 N·m"), ("35 N·m", "35 N"), ("16 kN·s", "16 kN·m"),
                 ("1/3 kg", "1/2 kg"), ("2 m/s²", "2 m/s⁻²"), ("[2–3]", "Levels 2 and 3"),
                 ("[test](example.org)", "example.org")] {
      precondition(!StudyClaimCheck.accepts(pair.0, context: pair.1), pair.0)
    }
    for question in ["What is voltage?", "Explain kinetic energy", "How do you measure length?",
                     "Which symbol represents angular speed?", "Why is my pressure reading higher?"] {
      precondition(StudyLookup(question) == nil, question)
    }
    for question in ["What voltage did the gauge read?", "State the measured load.", "How many turns?",
                     "Which force was recorded?", "How fast was it moving?"] {
      precondition(StudyLookup(question) == .quantity, question)
    }
    precondition(StudyLookup("Copy exactly what the author wrote") == .wording)
    precondition(StudyLookup("Who wrote this poem?") == .attribution)
    precondition(StudyLookup("Which year was this written?") == .date)
    precondition(StudyLookup("What is the part number?") == .identifier)
    precondition(StudyLookup.quantity.guidance(passages: ["A coil stores energy."]).contains("couldn’t find"))
    precondition(!StudyLookup.quantity.guidance(passages: ["The reading was −2.0 mV."]).contains("couldn’t find"))
    let truncated = StudyClaimCheck.passage("First. Load 9.815 kN.", budget: 14)
    precondition(truncated == "First.")
    precondition(StudyClaimCheck.passage("9.81 m/s²", budget: 2).isEmpty)
    precondition(StudyClaimCheck.passage("🔎. Details follow", budget: 5) == "🔎.")
    print("Evidence. 4 precise locators, 8 unsupported or stale cases, \(safe.count) valid and \(altered.count) altered responses, 3 byte limits.")
  }
}
