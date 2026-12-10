import AppKit
import SwiftUI
import ImagePlayground

enum StudyVisualKind: String, CaseIterable, Identifiable {
  case diagram = "Study diagram", illustration = "Illustration"
  var id: Self { self }
}

struct StudyDiagram: View {
  let title: String
  let facts: [String]
  let mechanics: Bool
  private let ink = Color(red: 0.09, green: 0.15, blue: 0.22)
  private let blue = Color(red: 0.12, green: 0.34, blue: 0.61)
  private let green = Color(red: 0.05, green: 0.41, blue: 0.36)

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(title).font(.system(size: 25, weight: .bold, design: .serif)).fixedSize(horizontal: false, vertical: true)
      if mechanics {
        HStack(spacing: 18) {
          Text("Mass  m").font(.title3.bold()).padding(20)
            .background(blue.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
          VStack(alignment: .leading, spacing: 10) {
            Label("Resultant force  F", systemImage: "arrow.right").foregroundStyle(blue)
            Label("Acceleration  a", systemImage: "arrow.right").foregroundStyle(green)
          }.font(.system(size: 16, weight: .semibold))
          Spacer()
          Text("F = ma").font(.system(size: 23, design: .serif).italic())
        }.padding(.vertical, 8)
      }
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(facts.enumerated()), id: \.offset) { i, fact in
          HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
              Circle().fill(i == 0 ? blue : green).frame(width: 9, height: 9)
              if i < facts.count - 1 { Rectangle().fill(green.opacity(0.34)).frame(width: 2) }
            }.frame(width: 12)
            Text(fact).font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
              .padding(.bottom, i == facts.count - 1 ? 0 : 14)
          }
        }
      }.fixedSize(horizontal: false, vertical: true)
    }.padding(28).frame(width: 580, alignment: .leading)
      .foregroundStyle(ink).background(Color(red: 0.97, green: 0.97, blue: 0.94))
      .environment(\.colorScheme, .light)
  }
}

@MainActor
struct StudyVisualSheet: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @State var kind: StudyVisualKind
  let onInsert: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var prompt = ""
  @State private var appleIllustration = false
  @State private var preview: NSImage?
  @State private var png: Data?
  @State private var status = ""
  @State private var job: Task<Void, Never>?
  @State private var requestID = UUID()
  @State private var provenance = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack { Text("Study visual").font(.title2.bold()); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
      Picker("Visual", selection: $kind) {
        ForEach(StudyVisualKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented)
      if kind == .illustration {
        Picker("Drawing engine", selection: $appleIllustration) {
          Text("Local concept sketch").tag(false)
          Text("Apple Image Playground").tag(true)
        }.onChange(of: appleIllustration) { _, _ in clear() }
        TextField("Describe the illustration", text: $prompt, axis: .vertical).lineLimit(2...4)
          .textFieldStyle(.roundedBorder)
      }
      if let preview {
        Image(nsImage: preview).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 275)
          .accessibilityLabel(kind.rawValue + " preview")
        Text(provenance).font(.caption).foregroundStyle(.secondary)
      }
      if !status.isEmpty { Text(status).foregroundStyle(.secondary).font(.callout) }
      HStack {
        if job != nil { ProgressView().controlSize(.small); Button("Cancel", action: cancel) }
        Spacer()
        Button("Generate " + kind.rawValue.lowercased(), action: generate)
          .disabled(job != nil || (kind == .illustration && prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        Button("Insert in note", action: insert).buttonStyle(.borderedProminent).disabled(png == nil)
      }
    }.padding(22).frame(minWidth: 410, idealWidth: 520)
      .onAppear { prompt = "A clear textbook illustration of " + session.title }
      .onChange(of: kind) { _, _ in clear() }.onChange(of: prompt) { _, _ in if kind == .illustration { clear() } }
      .onDisappear(perform: cancel)
  }

  private func cancel() { requestID = UUID(); job?.cancel(); job = nil; status = "" }
  private func clear() { cancel(); png = nil; preview = nil; provenance = "" }

  private func generate() {
    clear()
    let id = requestID, title = session.title, source = session.text, description = prompt
    let selected = kind
    job = Task {
      defer { if requestID == id { job = nil } }
      do {
        let image: NSImage
        if selected == .illustration && !appleIllustration {
          status = "Drawing concepts with the local model…"
          let plan = try await AssistantEngine.shared.sketchPlan(subject: description + "\n" + String(NoteFiles.body(source).prefix(450)))
          try Task.checkCancellation()
          guard requestID == id else { return }
          let cards = SketchCard.read(plan)
          guard !cards.isEmpty else { throw VisualFailure.render }
          let renderer = ImageRenderer(content: ConceptSketch(title: title, cards: cards))
          renderer.scale = 2
          guard let drawing = renderer.nsImage else { throw VisualFailure.render }
          image = drawing; provenance = "Local model · illustrated concepts"
        } else if selected == .illustration {
          guard #available(macOS 15.4, *) else { throw VisualFailure.illustration }
          status = "Generating with Apple Image Playground…"
          let creator = try await ImageCreator()
          guard creator.availableStyles.contains(.illustration) else { throw VisualFailure.illustration }
          var generated: CGImage?
          for try await item in creator.images(for: [.text(String(description.prefix(500)))], style: .illustration, limit: 1) {
            generated = item.cgImage; break
          }
          guard let generated else { throw VisualFailure.illustration }
          image = NSImage(cgImage: generated, size: .zero)
          guard requestID == id else { return }
          provenance = "Apple Image Playground illustration"
        } else {
          let lines = MarkdownBlock.parse(source).filter {
            !$0.isCode && $0.source.count >= 14 && !$0.source.hasPrefix("#") && !$0.source.hasPrefix(">") &&
              !$0.source.contains("](") && !$0.source.contains("[[") && !$0.source.hasPrefix("|")
          }.prefix(8).map { String($0.source.prefix(150)) }
          guard !lines.isEmpty else { throw VisualFailure.empty }
          status = "Choosing passages from this note…"
          var facts = Array(lines.prefix(3))
          var usedModel = false
          if lines.count > 1 {
            let numbered = lines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            if let response = try? await AssistantEngine.shared.answer(AssistantContext(note: numbered,
              question: "Which passages best explain this topic? Return up to three different passage numbers, comma separated, and nothing else.")) {
              let ids = response.text.split { !$0.isNumber }.compactMap { Int($0) }
              var seen = Set<Int>()
              let picks = ids.filter { (1...lines.count).contains($0) && seen.insert($0).inserted }
              if !picks.isEmpty { facts = picks.prefix(3).map { lines[$0-1] }; usedModel = true }
            }
          }
          try Task.checkCancellation()
          guard requestID == id else { return }
          let lower = (title + " " + lines.joined(separator:" ")).lowercased()
          let mechanics = lower.contains("newton") && lower.contains("mass") && lower.contains("acceleration") && lower.contains("force")
          let renderer = ImageRenderer(content: StudyDiagram(title: String(title.prefix(70)), facts: facts, mechanics: mechanics))
          renderer.scale = 2
          guard let rendered = renderer.nsImage else { throw VisualFailure.render }
          image = rendered
          provenance = usedModel ? "Local AI selection · passages from your note" : "Passages from your note · local layout"
        }
        try Task.checkCancellation()
        guard requestID == id else { return }
        guard let raw = image.tiffRepresentation,
              let data = NSBitmapImageRep(data: raw)?.representation(using: .png, properties: [:]) else { throw VisualFailure.render }
        png = data; preview = image; status = ""
      } catch {
        guard requestID == id, !Task.isCancelled else { return }
        status = selected == .illustration && appleIllustration ? "Image Playground couldn’t generate this illustration. \(error.localizedDescription) Choose Local concept sketch to use Aether’s model." : error.localizedDescription
      }
    }
  }

  private func insert() {
    guard session.note == note, let vault = session.vault, let png else { return }
    do {
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      defer { try? FileManager.default.removeItem(at: folder) }
      let file = folder.appendingPathComponent(kind == .diagram ? "Study diagram.png" : "Study illustration.png")
      try png.write(to: file, options: .atomic)
      let markdown = try NoteFiles.attach(file, to: note, in: vault)
      onInsert(markdown); dismiss()
    } catch { status = error.localizedDescription }
  }

  private enum VisualFailure: LocalizedError {
    case empty, illustration, render
    var errorDescription: String? {
      switch self {
      case .empty: "Write a sentence about the topic first."
      case .illustration: "On-device illustration requires a Mac with Apple Intelligence and available Image Playground models."
      case .render: "The diagram could not be rendered."
      }
    }
  }
}
