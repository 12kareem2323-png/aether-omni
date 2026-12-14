import SwiftUI

/// A short, keyboard-friendly review. Checking reveals the original evidence.
/// For free-form answers the learner decides whether to revisit the card.
struct ReviewRound: View {
  let note: URL?
  let vault: URL?
  let source: String
  let lecture: UUID?
  var pair: PassagePair? = nil
  let explain: (String) -> Void
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @AppStorage("AetherNotes.rememberQuiz") private var remember = true
  @FocusState private var focusedQuestion: String?
  @State private var round = StudyReview([])
  @State private var bank: [ReviewCard] = []
  @State private var cursor = 0
  @State private var progress: ReviewProgress?
  @State private var loading = true
  @State private var message: String?
  @State private var guess = ""
  @State private var checked = false
  @State private var hint = false
  @State private var restart = 0

  private var look: StudioLook { StudioLook(preset: theme) }
  private let limit = 5

  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack(alignment: .firstTextBaseline) {
        Text("Quick review").font(.system(size: 22, weight: .semibold, design: look.design))
          .accessibilityAddTraits(.isHeader)
        Spacer()
        if !round.cards.isEmpty {
          Text("\(min(round.cards.count, round.position + 1)) of \(round.cards.count)")
            .monospacedDigit().foregroundStyle(.secondary)
            .contentTransition(reduced ? .identity : .numericText())
        }
      }
      if loading {
        ProgressView("Finding questions…").controlSize(.small)
      } else if let message {
        Label(message, systemImage: "info.circle")
      } else if round.cards.isEmpty {
        ContentUnavailableView("Add an idea first", systemImage: "rectangle.and.pencil.and.ellipsis",
          description: Text("Try a few sentences, a completed class or a flashcard written as Question::Answer."))
      } else {
        HStack(spacing: 6) {
          ForEach(round.cards.indices, id: \.self) { i in
            Capsule().fill(i < round.position ? look.contrasting : i == round.position ? look.accent : look.ink.opacity(0.13))
              .frame(height: 5)
          }
        }.accessibilityHidden(true)
        if let card = round.current {
          practice(card).id(card.id + String(restart))
            .transition(reduced ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
        } else {
          finish
        }
        Label(note == nil ? "This review stays in this window. Nothing is added to your quiz history." :
              remember ? "Missed questions come first next time. Typed answers stay in this window." :
                "Quiz history is off. You can still repeat questions here.", systemImage: "lock")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .animation(reduced ? nil : .smooth(duration: 0.22), value: round.current?.id)
    .task {
      if remember, let note, let vault { progress = ReviewProgress.read(vault: vault, page: note) }
      let page = note, root = vault, text = source, sessionID = lecture, linked = pair
      let worker = Task.detached(priority: .userInitiated) {
        if let linked { return linked.cards() }
        return try StudyReview.from(page: page, body: text, session: sessionID, vault: root)
      }
      do {
        let items = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        bank = progress?.ordered(items) ?? items
        begin()
      } catch is CancellationError { return }
      catch { message = "This class or page has changed. Reopen the note and try again." }
      loading = false
    }
  }

  private func practice(_ card: ReviewCard) -> some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Label(card.label, systemImage: icon(card.source)).font(.callout.weight(.medium)).foregroundStyle(look.contrasting)
        Spacer(minLength: 4)
        if card.isGap { Text("Fill the gap").font(.caption).foregroundStyle(.secondary) }
      }
      Text(verbatim: card.prompt)
        .font(.system(size: 19, weight: .medium, design: look.design)).lineSpacing(4)
        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      if card.choices.isEmpty {
        if !checked {
          TextField(card.isGap ? "Missing word or value" : "Your answer", text: $guess)
            .textFieldStyle(.plain).focused($focusedQuestion, equals: card.id).onSubmit { reveal() }
            .padding(12).background(look.paper, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(look.accent.opacity(focusedQuestion == card.id ? 0.7 : 0.2)) }
            .task(id: card.id) {
              // Acquire focus once the new native field belongs to the sheet,
              // after the preceding card has released its first responder.
              await Task.yield()
              if !Task.isCancelled, round.current?.id == card.id, !checked { focusedQuestion = card.id }
            }
        }
      } else {
        ForEach(Array(card.choices.enumerated()), id: \.offset) { i, text in
          Button { guess = text; reveal() } label: {
            let icon = checked && text == card.answer ? "checkmark.circle.fill" :
              checked && text == guess ? "arrow.counterclockwise.circle" : "\(i + 1).circle"
            HStack(spacing: 10) {
              Image(systemName: icon).font(.title3)
              Text(verbatim: text)
              Spacer()
            }.contentShape(Rectangle()).padding(11)
              .background((checked && text == card.answer ? look.contrasting : look.accent)
                .opacity(checked && text == card.answer ? 0.20 : 0.08), in: RoundedRectangle(cornerRadius: 12))
          }.buttonStyle(.plain).disabled(checked)
            .keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: [])
            .accessibilityLabel("\(i + 1). " + text + (checked && card.answer == text ? ", correct" : ""))
        }
      }
      if checked {
        let matched = card.matches(guess)
        VStack(alignment: .leading, spacing: 7) {
          if !guess.isEmpty && card.choices.isEmpty && !matched {
            Text("Your answer · " + guess).foregroundStyle(.secondary).lineLimit(3)
          }
          Label(matched ? "That’s it" : card.choices.isEmpty ? "From your material" : "Check the working",
                systemImage: matched ? "checkmark.circle.fill" : "text.book.closed")
            .font(.headline).foregroundStyle(look.contrasting)
          Text(verbatim: card.answer).font(pair != nil && card.source == .card ? .body : .title3.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          if card.source != .card {
            Text(verbatim: card.context).lineSpacing(2).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
          .background(look.contrasting.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
        HStack(spacing: 9) {
          Button("Explain", systemImage: "sparkles") { explain(card.context) }
            .buttonStyle(StudioActionStyle(small: true)).help("Start a tutor conversation about this answer")
          Spacer(minLength: 3)
          if !matched && !card.choices.isEmpty {
            Button("Review again later", systemImage: "arrow.clockwise") { mark(false) }
              .buttonStyle(StudioActionStyle(prominent: true, small: true)).keyboardShortcut(.defaultAction)
          } else {
            Button("Again", systemImage: "arrow.clockwise") { mark(false) }
              .buttonStyle(StudioActionStyle(prominent: !matched, small: true))
              .keyboardShortcut(matched ? nil : .defaultAction)
            Button("Got it", systemImage: "checkmark") { mark(true) }
              .buttonStyle(StudioActionStyle(prominent: matched, small: true))
              .keyboardShortcut(matched ? .defaultAction : nil)
          }
        }
      } else {
        if hint, let help = card.hint {
          Label(help, systemImage: "lightbulb").font(.callout).foregroundStyle(look.contrasting)
        }
        HStack {
          if card.hint != nil {
            Button(hint ? "Hide hint" : "Hint", systemImage: "lightbulb") { hint.toggle() }
              .buttonStyle(StudioActionStyle(small: true))
          }
          Spacer()
          Button(pair != nil && card.source == .card ? "Compare passages" : guess.isEmpty ? "Show answer" : "Check answer",
                 systemImage: guess.isEmpty ? "eye" : "arrow.right") {
            reveal()
          }.buttonStyle(StudioActionStyle(prominent: true, small: true))
        }
      }
    }.padding(18).modifier(StudioSurface(radius: look.radius, tint: look.accent))
      .animation(reduced ? nil : .smooth(duration: 0.2), value: checked)
  }

  private var finish: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        VStack(alignment: .leading, spacing: 9) {
          Text(round.retry.isEmpty ? "Round complete" : "One more look?")
            .font(.system(size: 22, weight: .semibold, design: look.design))
          Text("\(round.learned) remembered · \(round.retry.count) to revisit").foregroundStyle(.secondary)
        }
        Spacer()
        ThemeIllustration(look: look).frame(width: 144, height: 90)
      }
      if !round.retry.isEmpty {
        Button("Retry missed questions", systemImage: "arrow.counterclockwise") { round.repeatMissed(); clear() }
          .buttonStyle(StudioActionStyle(prominent: true, small: true)).keyboardShortcut(.defaultAction)
      }
      Button(cursor < bank.count ? "Next round" : "Practise all again", systemImage: "rectangle.stack") {
        if cursor >= bank.count { cursor = 0 }
        begin()
      }.buttonStyle(StudioActionStyle(small: true))
    }.padding(18).modifier(StudioSurface(radius: look.radius, tint: look.contrasting))
  }

  private func icon(_ kind: ReviewCard.Source) -> String {
    switch kind {
    case .script: "doc.text"
    case .audio: "waveform"
    case .card: "rectangle.on.rectangle"
    case .note: "note.text"
    case .application: "function"
    }
  }
  private func reveal() { focusedQuestion = nil; checked = true }
  private func clear() { guess = ""; hint = false; checked = false; restart &+= 1 }
  private func begin() {
    round = StudyReview(Array(bank.dropFirst(cursor).prefix(limit)))
    cursor += round.cards.count
    clear()
  }
  private func mark(_ remembered: Bool) {
    guard checked, let card = round.current else { return }
    if remember, let note, let vault {
      // Read the current state before updating it so another window's
      // progress or a settings reset cannot be overwritten by this round.
      var log = ReviewProgress.read(vault: vault, page: note)
      log.mark(card, known: remembered)
      log.save()
    }
    round.mark(known: remembered)
    clear()
  }
}
