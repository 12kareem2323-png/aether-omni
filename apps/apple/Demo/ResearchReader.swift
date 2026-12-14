import SwiftUI
import WebKit

/// The question stays in this popover. WebKit only supplies the displayed
/// article or the selection. Closing the popover cancels the local work.
struct ResearchReader: View {
  @ObservedObject var tab: ResearchTab
  let notebook: SemanticNotebook?
  let creatingNote: Bool
  let close: () -> Void
  let clip: (String) -> Void

  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @FocusState private var focused: Bool
  @State private var question = ""
  @State private var busy = false
  @State private var reply: ResearchReading?
  @State private var message = ""
  @State private var pageID: UUID?
  @State private var index = 0
  @State private var job: Task<Void, Never>?

  var body: some View {
    let look = StudioLook(preset: theme)
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Label("Ask this page", systemImage: "sparkle.magnifyingglass")
          .font(.system(.headline, design: look.design)).foregroundStyle(look.accent)
        Spacer()
        Button("Close reader", systemImage: "xmark.circle.fill", action: close)
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
      }
      Text("Aether picks passages from the page or your selection on this Mac. Your question stays here.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 6) {
        TextField("Ask a question about this page", text: $question)
          .textFieldStyle(.plain).focused($focused).onSubmit { ask() }
          .accessibilityLabel("Question for this page")
        if !question.isEmpty {
          Button("Clear question", systemImage: "xmark.circle.fill") { question = ""; focused = true }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
        }
      }.padding(10).background(look.paper, in: look.tile(10))
        .overlay { look.tile(10).strokeBorder(look.accent.opacity(focused ? 0.65 : 0.18)) }
      HStack {
        Button("Key passages", systemImage: "text.quote") {
          question = ""
          ask()
        }.buttonStyle(StudioActionStyle(small: true))
        Spacer()
        if busy {
          ProgressView().controlSize(.small)
          Button("Stop") { cancel() }
        } else {
          Button("Find answer", systemImage: "arrow.up") { ask() }
            .buttonStyle(StudioActionStyle(prominent: true, small: true))
            .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      if let answer = reply, let id = pageID, answer.quotes.indices.contains(index) {
        Divider()
        HStack(spacing: 5) {
          Text(answer.selection ? "Your selection" : (answer.url.host ?? "Page"))
            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
          Spacer(minLength: 8)
          if answer.quotes.count > 1 {
            Button("Previous quote", systemImage: "chevron.left") { index -= 1 }
              .labelStyle(.iconOnly).disabled(index == 0)
            Text("\(index+1) / \(answer.quotes.count)").monospacedDigit()
            Button("Next quote", systemImage: "chevron.right") { index += 1 }
              .labelStyle(.iconOnly).disabled(index + 1 == answer.quotes.count)
          }
        }.font(.caption).buttonStyle(.borderless)
        let quote = answer.quotes[index]
        ScrollView {
          Text(verbatim: quote).lineSpacing(3).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        }.frame(height: 120).background(look.accent.opacity(0.08), in: look.tile(12)).id(index)
        Text((answer.modelRanked ? "Local AI selected the first passage." : "Direct quote from this source.") +
             (answer.limited ? " Only part of the page was checked." : ""))
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button("Show on page", systemImage: "scope") {
            guard tab.onPage(id, answer.url) else { changedPage(); return }
            job?.cancel()
            job = Task {
              let result = try? await tab.web.find(String(quote.prefix(95)))
              guard !Task.isCancelled, tab.onPage(id, answer.url) else { return }
              if result?.matchFound == true { close() }
              else { message = "The text may have changed. Try selecting it in the page." }
            }
          }.buttonStyle(.borderless)
          Spacer()
          Button(creatingNote ? "Save as note" : "Clip quote", systemImage: "text.badge.plus") {
            guard tab.onPage(id, answer.url),
                  let markup = ResearchReading.citation(title: answer.title, url: answer.url, passage: quote)
            else { changedPage(); return }
            clip(markup)
          }.buttonStyle(StudioActionStyle(prominent: true, small: true))
        }
      }
      if !message.isEmpty {
        Text(message).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(width: 320).padding(16)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: reply != nil)
    .onAppear {
      if !tab.lastQuery.isEmpty { question = String(tab.lastQuery.prefix(260)) }
      focused = true
    }
    .onChange(of: question) { _, newValue in
      if newValue.count > 260 { question = String(newValue.prefix(260)) }
      // A submitted blank (Key passages) is also a valid request.
      if newValue != lastSubmitted { cancel() }
    }
    .onDisappear { cancel() }
    .onExitCommand { close() }
  }

  @State private var lastSubmitted: String?

  private func changedPage() {
    cancel()
    message = "The page changed. Ask about the new page."
  }

  private func cancel() {
    job?.cancel()
    job = nil
    busy = false
    lastSubmitted = nil
    reply = nil
    message = ""
  }

  private func ask() {
    cancel()
    let id = tab.pageID, query = question
    lastSubmitted = query
    busy = true
    job = Task {
      defer { if !Task.isCancelled { busy = false } }
      do {
        let input = try await tab.article(onlySelection: false)
        try Task.checkCancellation()
        guard !input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          message = "No readable paragraphs here. Open a result or highlight a passage and try again."
          return
        }
        let reading = try await ResearchReading.read(input, question: query, notebook: notebook)
        try Task.checkCancellation()
        guard tab.onPage(id, input.url) else { changedPage(); return }
        guard !reading.quotes.isEmpty else {
          message = "I couldn’t find a matching passage in the text I could read. Try a shorter question or select a paragraph."
          return
        }
        index = 0
        reply = reading
        pageID = id
      } catch {
        if !Task.isCancelled { message = "I couldn’t read this page. Try highlighting the text you want to use." }
      }
    }
  }
}
