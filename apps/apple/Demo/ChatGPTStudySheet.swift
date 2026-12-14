import AppKit
import SwiftUI

/// The student's last step before an online request is always an editable,
/// exact preview. Turning pages in the library never updates a pending prompt.
struct ChatGPTStudySheet: View {
  @ObservedObject var session: NotesSession
  @StateObject private var account = ChatGPTConnection()
  @State private var selection = [URL]()
  @State private var search = ""
  @State private var question = ""
  @State private var preview = ""
  @State private var problem = ""
  @State private var shortened = false
  @State private var copied = false
  @State private var didLoad = false
  @State private var connecting = false
  @State private var loading = false
  @State private var packet: Task<Void, Never>?
  @State private var phase: Phase = .choose
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduced
  @FocusState private var writing: Bool
  private var look: StudioLook { session.vaultStyle.look }
  private enum Phase: String { case choose = "Choose notes", review = "Review", answer = "Answer" }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack(spacing: 12) {
        Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.title2)
          .foregroundStyle(look.accent).frame(width: 44, height: 44)
          .background(look.accent.opacity(0.12), in: look.tile(14))
        VStack(alignment: .leading, spacing: 3) {
          Text("Ask ChatGPT").font(.system(size: 21, weight: .semibold, design: look.design))
          Text("Online  ·  \(phase.rawValue)").font(.callout).foregroundStyle(.secondary)
            .contentTransition(.opacity)
        }
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(StudioActionStyle(small: true))
          .keyboardShortcut(.cancelAction)
      }
      Group {
        switch phase {
        case .choose: choose
        case .review: review
        case .answer: response
        }
      }.transition(reduced ? .identity : .opacity.combined(with: .offset(y: 6)))
      if !problem.isEmpty {
        Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Divider()
      HStack(spacing: 8) {
        if account.pending { ProgressView().controlSize(.small) }
        else { Image(systemName: account.connected ? "checkmark.seal.fill" : "person.crop.circle").foregroundStyle(look.accent) }
        Text(didLoad ? account.status : "Optional connection through Codex").font(.callout).lineLimit(3)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 4)
        if account.connected {
          if account.pending { Button("Stop") { account.cancelQuestion(); connecting = false } }
          else { Button("Disconnect") { account.disconnect() } }
        } else if account.waitingForLogin {
          Button("Cancel sign-in") { connecting = false; account.cancelLogin() }
        } else if account.ready {
          Button("Sign in with ChatGPT…") { account.connect() }.disabled(account.pending)
        } else {
          if didLoad {
            Link("Setup", destination: URL(string: "https://developers.openai.com/codex/cli/")!)
          }
          Button(didLoad ? "Retry" : "Connect ChatGPT…") {
            connecting = true; didLoad = true; account.start()
          }
        }
      }.buttonStyle(StudioActionStyle(small: true))
    }
    .foregroundStyle(look.ink)
    .padding(20)
    .frame(width: min(720, max(478, (NSScreen.main?.visibleFrame.width ?? 960) - 82)),
           height: min(642, max(432, (NSScreen.main?.visibleFrame.height ?? 800) - 118)))
    .background { WorkspaceBackdrop() }
    .animation(reduced ? nil : .snappy(duration: 0.23), value: phase)
    .onAppear {
      if let url = session.note { selection = [url] }
      writing = true
    }
    .onChange(of: account.ready) { _, ready in
      if ready && connecting {
        connecting = false
        if !account.connected { account.connect() }
      }
    }
    .onDisappear { packet?.cancel(); account.stop() }
  }

  private var choose: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Choose up to five notes. Review the text before anything goes to ChatGPT. For offline questions, use Ask my notes.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        TextField("Find a note", text: $search).textFieldStyle(.roundedBorder)
        Text("\(selection.count) of \(StudyPacket.maximumPages)").monospacedDigit().foregroundStyle(.secondary)
        Button("Clear") { selection.removeAll() }.buttonStyle(.borderless).disabled(selection.isEmpty)
      }
      ScrollView {
        LazyVStack(spacing: 3) {
          let pages = visible
          ForEach(pages) { page in
            let chosen = selection.contains(page.url)
            Button {
              if chosen { selection.removeAll { $0 == page.url } }
              else if selection.count < StudyPacket.maximumPages { selection.append(page.url) }
            } label: {
              HStack(spacing: 11) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(chosen ? look.accent : look.ink.opacity(0.5))
                  .contentTransition(reduced ? .identity : .symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                  Text(verbatim: page.title).font(.body.weight(.medium)).lineLimit(1)
                  Text(verbatim: session.relativePath(page)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if let i = selection.firstIndex(of: page.url) {
                  Text("Note \(i + 1)").font(.caption).foregroundStyle(look.accent)
                }
              }.padding(.horizontal, 12).padding(.vertical, 6)
                .background(chosen ? look.accent.opacity(0.12) : .clear, in: look.tile(10))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!chosen && selection.count >= StudyPacket.maximumPages)
              .accessibilityAddTraits(chosen ? .isSelected : [])
          }
          if pages.isEmpty { Text("No matching notes").foregroundStyle(.secondary).padding() }
        }.padding(5)
      }.frame(minHeight: 76).modifier(StudioSurface(radius: 15))
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          action("Study guide", "book", "Summarise the key ideas. Then list what to practise, tasks and deadlines that are explicitly stated. Cite the note numbers.")
          action("Quiz me", "questionmark.circle", "Ask five short revision questions from the notes. Put the answers and note numbers in a separate section.")
          action("Compare", "arrow.triangle.branch", "Explain where these notes agree, how they differ and what I should check. Refer to the note numbers.")
          action("Explain simply", "lightbulb", "Explain the main concept in plain English. Give a worked example, labelled as an example, and ask a check question.")
        }.padding(2)
      }
      TextField("What would you like to understand?", text: $question, axis: .vertical)
        .lineLimit(2...4).textFieldStyle(.plain).focused($writing)
        .padding(11).background(look.paper, in: look.tile(14))
        .overlay { look.tile(14).strokeBorder(look.accent.opacity(writing ? 0.64 : 0.18)) }
      HStack {
        Text("No recordings or attached files").font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(loading ? "Preparing…" : "Review message", systemImage: "arrow.right") { prepare() }
          .buttonStyle(StudioActionStyle(prominent: true))
          .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.disabled(loading)
  }

  private func action(_ title: String, _ icon: String, _ text: String) -> some View {
    Button(title, systemImage: icon) { question = text; writing = true }
      .buttonStyle(StudioActionStyle(small: true))
  }

  private var visible: [NoteFile] {
    let chosen = selection.compactMap { session.indexedNote($0) }
    let remaining = session.catalog.notes.lazy.filter { item in
      !selection.contains(item.url) && (search.isEmpty || item.title.localizedCaseInsensitiveContains(search) ||
        session.relativePath(item).localizedCaseInsensitiveContains(search))
    }
    return chosen + Array(remaining.prefix(80))
  }

  private var review: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("This is the complete message. Edit or remove anything private. Sending uses your ChatGPT plan through Codex.")
        .font(.callout).fixedSize(horizontal: false, vertical: true)
      if shortened {
        Label("Long notes were shortened to fit. Check the excerpts.", systemImage: "scissors").font(.callout)
      }
      TextEditor(text: $preview).font(.system(size: 14)).scrollContentBackground(.hidden)
        .padding(10).background(look.paper, in: look.tile(13))
        .accessibilityLabel("Full message to ChatGPT")
        .onChange(of: preview) { copied = false }
      HStack {
        Button("Back") { phase = .choose; problem = "" }
        Button(copied ? "Copied" : "Copy message") { copy(preview) }.help("Copy for manual use in ChatGPT")
        if copied { Link("ChatGPT ↗", destination: URL(string: "https://chatgpt.com/")!) }
        Spacer()
        Button("Send to ChatGPT", systemImage: "paperplane.fill") {
          account.ask(preview)
          if account.pending { phase = .answer; copied = false }
        }.buttonStyle(StudioActionStyle(prominent: true, small: true))
          .disabled(!account.connected || account.pending || tooLong || preview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.buttonStyle(StudioActionStyle(small: true))
      if tooLong { Text("Shorten this message before sending.").font(.caption).foregroundStyle(.secondary) }
    }
  }

  private var tooLong: Bool { preview.utf8.count > StudyPacket.maxBytes }
  private var response: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Check the answer against your notes before using it. Saving makes a separate draft.")
        .font(.callout).foregroundStyle(.secondary)
      ScrollView {
        Text(verbatim: account.answer.isEmpty ? account.status : account.answer)
          .textSelection(.enabled).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(13)
      }.background(look.paper, in: look.tile(15))
      HStack {
        Button("Back to message") { phase = .review; copied = false }.disabled(account.pending)
        Button(copied ? "Copied" : "Copy answer") { copy(account.answer) }.disabled(account.pending || account.answer.isEmpty)
        Spacer()
        Button("Save as new note", systemImage: "square.and.pencil") {
          if session.keepStudyDraft(account.answer) { dismiss() }
          else { problem = session.error ?? "Could not create the draft." }
        }.buttonStyle(StudioActionStyle(prominent: true, small: true)).disabled(!account.finished || account.pending)
      }.buttonStyle(StudioActionStyle(small: true))
    }
  }

  private func copy(_ value: String) {
    let board = NSPasteboard.general
    board.clearContents()
    copied = board.setString(value, forType: .string)
  }

  private func prepare() {
    guard let root = session.vault, session.save() else { problem = "Save your changes first."; return }
    let pages = selection.compactMap { session.indexedNote($0) }
    guard pages.count == selection.count else { problem = "A selected note moved. Clear the selection and try again."; return }
    let prompt = question
    problem = ""; copied = false; loading = true
    packet = Task {
      defer { loading = false }
      do {
        let value = try await StudyPacket.review(question: prompt, pages: pages, in: root)
        guard !Task.isCancelled, session.vault == root else { return }
        preview = value.text; shortened = value.shortened; phase = .review
      } catch {
        if !Task.isCancelled { problem = error.localizedDescription }
      }
    }
  }
}
