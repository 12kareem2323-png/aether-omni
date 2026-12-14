import SwiftUI

/// Sheets own the entire conversation. Closing one cancels the local worker.
/// Previous turns are never stored as student-authored notes.
struct TutorView: View {
  @ObservedObject var session: NotesSession
  let request: TutorRequest
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduced
  @FocusState private var typing: Bool
  @State private var input = ""
  @State private var question = ""
  @State private var route: TutorRoute?
  @State private var turn: TutorTurn?
  @State private var job: Task<Void, Never>?
  @State private var problem: String?
  @State private var revision = UUID()
  @State private var includeRelated = false
  @State private var usePage = true
  @State private var earlier: [TutorTurn] = []
  @State private var earlierShown = false
  @State private var correction: String?
  @State private var currentCalculation: LessonCalculation?
  @State private var previousResult: String?
  @State private var comparisonActive = true
  @State private var studiedAnswer: String?
  @State private var linkExplanation: TutorTurn?
  private var pair: PassagePair? { comparisonActive ? request.comparison : nil }
  private var comparing: Bool { pair != nil }
  private var excerpt: String? { studiedAnswer ?? (comparisonActive ? request.selectedPassage : nil) }
  @State private var added = false
  @State private var assistant = false
  private var look: StudioLook { session.vaultStyle.look }
  private var note: String { NoteFiles.body(session.text) }
  private var screen: CGSize {
    (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 885, height: 750)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Image(systemName: look.icon("sparkles")).font(.title2)
          .foregroundStyle(look.accent).frame(width: 36, height: 36)
          .background(look.accent.opacity(0.12), in: Circle())
        VStack(alignment: .leading, spacing: 3) {
          Text("Study tutor").font(.system(size: 18, weight: .semibold, design: look.design))
          Text(scope)
            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 5)
        if route != nil || !question.isEmpty {
          Button("Start over", systemImage: "arrow.counterclockwise") { reset() }.buttonStyle(StudioActionStyle(small: true))
        }
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(prominent: true))
          .keyboardShortcut(.cancelAction)
      }
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            Color.clear.frame(height: 1).id("top")
            if !earlier.isEmpty {
              DisclosureGroup("Earlier in this conversation", isExpanded: $earlierShown) {
                ForEach(earlier.indices, id: \.self) { i in
                  let item = earlier[i]
                  VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: item.question).fontWeight(.semibold)
                    if !item.answer.isEmpty { Text(verbatim: item.answer) }
                    Text(verbatim: item.check).foregroundStyle(look.contrasting)
                  }
                  .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                  .padding(12).modifier(StudioSurface(radius: 15))
                }
              }.font(.callout).padding(.bottom, 4)
            }
            if let excerpt, route != .review {
              HStack(alignment: .top, spacing: 9) {
                Image(systemName: "text.quote").foregroundStyle(look.contrasting)
                Text(verbatim: excerpt).font(.callout).lineLimit(3).textSelection(.enabled)
                  .frame(maxWidth: .infinity, alignment: .leading)
              }.padding(12).modifier(StudioSurface(radius: 14, tint: look.contrasting))
                .help(excerpt)
            }
            if route != .review && !question.isEmpty && !(excerpt != nil && question == request.prompt) {
              Text(verbatim: question).font(.body.weight(.medium)).foregroundStyle(look.ink)
                .padding(.vertical, 9).padding(.horizontal, 14)
                .background(look.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if job != nil {
              HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Thinking on this Mac…").foregroundStyle(.secondary)
              }.padding(.vertical, 10)
            } else if let problem {
              Label(problem, systemImage: "exclamationmark.circle")
              Button("Try again") { ask(question) }.buttonStyle(StudioActionStyle(small: true))
            } else {
              switch route {
              case .lesson(let subject):
                if let correction {
                  Label(correction, systemImage: "info.circle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .padding(12).modifier(StudioSurface(radius: 13, tint: look.contrasting))
                }
                if let previousResult {
                  Label("Previous result  " + previousResult, systemImage: "arrow.uturn.right")
                    .font(.callout).foregroundStyle(.secondary)
                }
                LessonLab(start: currentCalculation ?? LessonCalculation(subject), session: session) { change in
                  correction = nil
                  currentCalculation = change
                }.id(revision)
                if session.note != nil && !hasSolution {
                  Button(added ? "Example added" : "Add worked example to note", systemImage: added ? "checkmark" : "text.append") {
                    addExample(subject.lesson)
                  }.buttonStyle(StudioActionStyle(small: true)).disabled(added)
                }
              case .chooseOmega: clarify
              case .writing: writing
              case .review:
                if let pair {
                  if let answer = linkExplanation {
                    Button("Back to explanation", systemImage: "chevron.backward") {
                      reset(fresh: false)
                      turn = answer
                      question = answer.question
                      route = .ask
                    }.buttonStyle(StudioActionStyle(small: true))
                  }
                  ReviewRound(note: nil, vault: nil, source: "", lecture: nil, pair: pair) { context in
                    if context == pair.context, let answer = linkExplanation {
                      reset(fresh: false)
                      turn = answer
                      question = answer.question
                      route = .ask
                    } else {
                      reset()
                      studiedAnswer = context
                      ask("Explain this")
                    }
                  }.id(revision)
                } else if session.note != nil && usePage || excerpt != nil {
                  ReviewRound(note: excerpt == nil ? session.note : nil, vault: session.vault,
                              source: excerpt ?? session.text, lecture: comparisonActive ? request.reviewSession : nil) { context in
                    reset()
                    studiedAnswer = context
                    ask("Explain this")
                  }.id(revision)
                } else {
                  ContentUnavailableView("Choose a note to practise", systemImage: "rectangle.stack",
                    description: Text(session.note == nil ? "Open a note and ask “Quiz me”, or try a physics lesson." :
                                      "Switch to This note to use its text and class material."))
                  if session.note != nil {
                    Button("Switch to This note") { usePage = true }.buttonStyle(StudioActionStyle(small: true))
                  }
                  Button("Physics lessons") { reset() }.buttonStyle(StudioActionStyle(small: true))
                }
              case .ask:
                if let turn { response(turn) }
              case nil: welcome
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 3).padding(.bottom, 6)
        }
        .onChange(of: revision) { _, _ in reader.scrollTo("top", anchor: .top) }
      }
      .frame(minHeight: 234, idealHeight: 460, maxHeight: .infinity)
      if route != .review { composer }
    }
    .foregroundStyle(look.ink)
    .padding(19)
    .frame(width: min(651, max(549, screen.width - 86)), height: min(695, max(428, screen.height - 108)))
    .background { WorkspaceBackdrop() }
    .animation(reduced ? nil : .easeOut(duration: 0.18), value: route)
    .onAppear {
      typing = true
      if question.isEmpty && !request.prompt.isEmpty { ask(request.prompt) }
    }
    .onDisappear { job?.cancel() }
    .sheet(isPresented: $assistant) {
      VStack(alignment: .trailing, spacing: 0) {
        Button("Done") { assistant = false }.keyboardShortcut(.cancelAction).padding(12)
        ScrollView { AssistantPanel(text: note).padding(18) }
      }.frame(minWidth: 452, minHeight: 355).background { WorkspaceBackdrop() }
    }
  }

  private var scope: String {
    if case .lesson = route { return "On this Mac · Formula and practice" }
    if studiedAnswer != nil { return "On this Mac · Practice answer" }
    if excerpt != nil { return "On this Mac · Selection only" }
    if comparing { return route == .review ? "On this Mac · Two passages only" : "Comparing two passages on this Mac" }
    return session.note == nil || !usePage ? "On this Mac" : "On this Mac · " + session.title
  }

  private var hasSolution: Bool {
    guard let currentCalculation, case .solved = currentCalculation.answer else { return false }
    return true
  }

  private var composerHint: String {
    if let hint = currentCalculation?.suggestedFollowUp { return hint }
    return turn == nil ? "Ask a question, or describe what’s unclear" : "Reply or ask a follow-up"
  }

  @ViewBuilder private var composer: some View {
      if comparing && linkExplanation != nil {
        HStack {
          Button("Quiz these passages", systemImage: "rectangle.stack") { ask("Quiz these passages") }
            .buttonStyle(StudioActionStyle(small: true)).disabled(job != nil)
          Spacer()
          Text("Only these two excerpts").font(.caption).foregroundStyle(.secondary)
        }
      } else if session.note != nil && !comparing && excerpt == nil {
        HStack(spacing: 9) {
          StudioTabs(items: [true, false], selected: $usePage, title: { $0 ? "This note" : "General" })
            .frame(width: 156)
            .disabled(job != nil)
            .onChange(of: usePage) { reset(keepingInput: true) }
          if usePage && session.semanticSuggestions {
            Toggle("Related notes", isOn: $includeRelated)
              .toggleStyle(.switch).controlSize(.small)
              .help("Use up to two passages from other notes. Changing sources starts a new conversation.")
              .disabled(job != nil)
              .onChange(of: includeRelated) { reset(keepingInput: true) }
          }
          Spacer(minLength: 2)
          if usePage {
            Button("Summarise note", systemImage: "doc.text") { assistant = true }
              .buttonStyle(.link).help("Summarise or ask about the current note only.")
          } else {
            Text("Your notes stay out of this answer.").font(.caption).foregroundStyle(.secondary)
          }
        }.font(.callout)
      }
      HStack(spacing: 11) {
        Image(systemName: "text.bubble").foregroundStyle(look.accent).font(.title3)
        TextField(composerHint,
                  text: $input).textFieldStyle(.plain).font(.system(size: 14))
          .focused($typing).onSubmit { if job == nil { ask(input) } }
        if job == nil {
          Button("Ask", systemImage: "arrow.up") { ask(input) }
            .buttonStyle(StudioActionStyle(prominent: true, small: true))
            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else {
          Button("Stop", systemImage: "stop.fill") { reset(keepQuestion: true) }
            .buttonStyle(StudioActionStyle(small: true))
        }
      }.padding(10).modifier(StudioSurface(radius: 20))
  }

  private var welcome: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 6) {
        Text("What’s puzzling you?").font(.system(size: 23, weight: .semibold, design: look.design))
        Text("Ask about your notes or try a worked example.").font(.callout)
          .foregroundStyle(look.ink.opacity(0.78)).frame(maxWidth: 270, alignment: .leading)
      }
      .padding(18).frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
      .background { ThemeIllustration(look: look).frame(width: 182).frame(maxWidth: .infinity, alignment: .trailing) }
      .background(look.paper).clipShape(RoundedRectangle(cornerRadius: look.radius))
      if usePage && !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        HStack {
          Button("Explain this note", systemImage: "lightbulb") { ask("Explain this note") }
          Button("Quiz me", systemImage: "rectangle.stack") { ask("Quiz me") }
          Button("Help me write", systemImage: "square.and.pencil") { show(.writing) }
        }.buttonStyle(StudioActionStyle(small: true))
      }
      Text("Try a physics lesson").font(.headline)
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
        ForEach(TutorSubject.allCases) { subject in
          Button { show(.lesson(subject)) } label: {
            HStack(spacing: 8) {
              Image(systemName: subject.lesson.symbol).foregroundStyle(look.accent).frame(width: 21)
              Text(subject.lesson.title).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
              Spacer(minLength: 0)
              Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }.padding(11).frame(maxWidth: .infinity, minHeight: 42)
              .background(look.accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }
    }
  }

  private var clarify: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Which omega do you mean?").font(.title2.weight(.semibold))
      Text("The two symbols look similar. Which one did you see in class?")
      ForEach([TutorSubject.angular, .resistance]) { subject in
        Button { show(.lesson(subject)) } label: {
          HStack(spacing: 14) {
            Text(subject == .angular ? "ω" : "Ω").font(.system(size: 35, design: .serif))
              .frame(width: 46).foregroundStyle(look.accent)
            VStack(alignment: .leading, spacing: 4) {
              Text(subject.lesson.title).font(.headline)
              Text(subject == .angular ? "Wheel speed or radians per second" : "An electrical circuit with a resistor")
                .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(subject.lesson.formula).font(.headline)
            Image(systemName: "chevron.right")
          }.padding(14).modifier(StudioSurface(radius: 18)).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
  }

  private var writing: some View {
    VStack(alignment: .leading, spacing: 13) {
      Text("Explain it in your own words").font(.title2.weight(.semibold))
      Text("Start with the idea, then show why it matters. Use one observation from your class.")
      ForEach(["What did you change or observe?", "What happened? Include the value and unit if you measured it.",
               "Why do you think that happened?", "Which detail would you check next?"], id: \.self) { text in
        Label(text, systemImage: "circle.dotted").font(.body.weight(.medium))
      }
      Text("Try writing the first sentence below. I’ll ask a question about it.").foregroundStyle(.secondary)
    }
  }

  private func response(_ item: TutorTurn) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      if !item.answer.isEmpty {
        Text(verbatim: item.answer).font(.system(size: 15)).lineSpacing(3).textSelection(.enabled)
      }
      Label(item.check, systemImage: "bubble.left.and.text.bubble.right")
        .font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).modifier(StudioSurface(radius: 17, tint: look.contrasting))
      if item.fromModel {
        Text(item.excerpts.isEmpty ? "Local AI · General knowledge. Check important details." :
               "Local AI · Check this answer against the passages below.").font(.caption).foregroundStyle(.secondary)
      }
      if !item.excerpts.isEmpty {
        if comparing {
          VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(item.excerpts.split(whereSeparator: \.isNewline).enumerated()), id: \.offset) { _, source in
              Label(String(source), systemImage: "text.quote").font(.callout).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(12).modifier(StudioSurface(radius: 14))
        } else {
          DisclosureGroup("Passages used") {
            Text(verbatim: item.excerpts).font(.callout).textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
          }
        }
      }
    }
  }

  private func addExample(_ lesson: Lesson) {
    guard let noteURL = session.note, session.indexedNote(noteURL) != nil else { return }
    let eol = session.text.first(where: \.isNewline).map(String.init) ?? "\n"
    let lines = ["", "", "### " + lesson.title, lesson.formula, "", lesson.example, "",
                 "[College Physics 2e](\(lesson.textbook?.absoluteString ?? ""))", ""]
    session.changeStructure(session.text + lines.joined(separator: eol), undo: nil, action: "Add Worked Example", caret: false)
    added = session.save()
    if !added { problem = session.error }
  }

  private func reset(keepQuestion: Bool = false, keepingInput: Bool = false, fresh: Bool = true) {
    if fresh {
      earlier.removeAll()
      currentCalculation = nil
      previousResult = nil
      linkExplanation = nil
      comparisonActive = false
      studiedAnswer = nil
    }
    earlierShown = false
    correction = nil
    job?.cancel()
    job = nil
    revision = UUID()
    if !keepingInput { input = keepQuestion ? question : "" }
    question = ""
    turn = nil
    problem = nil
    added = false
    route = nil
    typing = true
  }

  private func show(_ next: TutorRoute) {
    reset()
    route = next
    if case .lesson(let subject) = next {
      currentCalculation = LessonCalculation(subject, question: question)
    }
  }

  private func ask(_ prompt: String) {
    let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, job == nil else { return }
    let topic = route, prior = turn
    let original = currentCalculation
    let fromSelection = original == nil && prior == nil && question.isEmpty && text == request.prompt
    reset(fresh: false)
    if let prior { earlier = Array((earlier + [prior]).suffix(6)) }
    question = String(text.prefix(225))
    let newQuestion = question
    let current = revision
    let comparison = pair?.context
    let passage = excerpt
    let source = passage ?? (usePage ? note : "")
    let notebook = session.semanticNotebook
    let vault = session.vault
    let pages = session.catalog.notes
    let page = usePage ? session.note.flatMap { session.indexedNote($0) } : nil
    let related = usePage && includeRelated
    job = Task {
      defer { if current == revision { job = nil } }
      do {
        let step = await TutorStep.next(newQuestion, current: original, previousRoute: topic, hasAnswer: prior != nil,
                                        comparing: comparison != nil, selection: fromSelection ? passage : nil,
                                        context: source, local: notebook)
        try Task.checkCancellation()
        guard revision == current else { return }
        if step.route == .review { typing = false; earlier.removeAll() }
        route = step.route
        if step.route != .ask {
          previousResult = step.previous
          currentCalculation = step.calculation
          correction = step.guidance
          return
        }
        let context: String
        if let original {
          let item = original.subject.lesson
          var example = item.example
          if case .solved(let working) = original.answer {
            example = original.markdown(for: working)
            if let previousResult { example += "\nPrevious result " + previousResult }
          }
          context = [item.title, item.formula, example, item.explanation, comparison ?? ""].joined(separator: "\n")
        } else if let comparison { context = comparison }
        else if let passage {
          context = passage
        } else {
          context = try await TutorStudyNotes.collect(page: page, draft: source, vault: vault, notes: pages,
                                                      includeRelated: related, query: newQuestion, notebook: notebook).text
        }
        try Task.checkCancellation()
        let askFromNote = !context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || newQuestion.lowercased() == "explain this note"
        if askFromNote && comparison == nil && passage == nil && prior == nil && topic == nil,
           (try? await TutorStudyNotes.missingTopic(question: newQuestion, context: context, notebook: notebook)) == true {
          guard !Task.isCancelled, current == revision else { return }
          turn = TutorTurn(question: newQuestion, answer: "I couldn’t find that topic in this note. Try General or use related notes.",
                           check: "Which part of the note should we look at?", excerpts: context, fromModel: false)
          return
        }
        let reply = try await TutorTurn.make(question: topic == .writing ? "Help me improve this sentence by asking a question. " + newQuestion : newQuestion,
                                             context: context, previous: prior, grounded: askFromNote)
        try Task.checkCancellation()
        if revision == current {
          turn = reply
          if comparison != nil && linkExplanation == nil { linkExplanation = reply }
        }
      } catch is CancellationError { }
      catch { if revision == current { problem = error.localizedDescription } }
    }
  }
}
