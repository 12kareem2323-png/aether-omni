import SwiftUI

struct KanbanView: View {
  @ObservedObject var session: NotesSession
  let undo: UndoManager?
  @Environment(\.dismiss) private var dismiss
  @State private var cardTitle = ""
  @State private var selectedColumn: Int?
  @State private var dragScope = UUID()
  @State private var problem: String?
  @State private var board: KanbanDocument?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Kanban", systemImage: "rectangle.split.3x1").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if let board {
        Text(session.title).font(.headline)
        if board.columns.isEmpty {
          Text("Add a level-two heading (##) in this board’s Markdown to create a column.")
        } else {
          HStack {
            TextField("New card", text: $cardTitle)
            Picker("Column", selection: Binding(get: { selectedColumn ?? board.columns[0].id }, set: { selectedColumn = $0 })) {
              ForEach(board.columns) { c in Text(c.title).tag(c.id) }
            }.frame(maxWidth: 215)
            Button("Add card") {
              guard let next = board.addingCard(cardTitle, to: selectedColumn ?? board.columns[0].id) else { return }
              if apply(next, board) { cardTitle = "" }
            }.disabled(cardTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
          ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: 12) {
              ForEach(board.columns) { column in
                VStack(alignment: .leading, spacing: 8) {
                  Text(column.title).font(.headline).padding(.bottom, 3)
                  ForEach(column.cards) { card in
                    HStack(alignment: .top) {
                      Image(systemName: card.done ? "checkmark.square" : "square").accessibilityHidden(true)
                      Text(verbatim: card.title).frame(maxWidth: .infinity, alignment: .leading)
                      Menu {
                        ForEach(board.columns) { destination in
                          Button("Move to \(destination.title)") { move(card.id, to: destination.id, in: board) }
                        }
                        if let index = column.cards.firstIndex(where: { $0.id == card.id }) {
                          if index > 0 { Button("Move up") { move(card.id, to: column.id, before: column.cards[index - 1].id, in: board) } }
                          if index + 1 < column.cards.count { Button("Move down") { move(card.id, to: column.id, before: index+2 < column.cards.count ? column.cards[index+2].id : nil, in: board) } }
                        }
                      } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                      .accessibilityLabel("Move " + card.title)
                    }.padding(8).background(.background, in: RoundedRectangle(cornerRadius: 7))
                    .draggable(dragScope.uuidString + ":" + String(card.id))
                    .dropDestination(for: String.self) { items, _ in drop(items, column.id, card.id, board) }
                  }
                  Color.clear.frame(height: 35).contentShape(Rectangle())
                }.padding(10).frame(width: 205, alignment: .topLeading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .dropDestination(for: String.self) { items, _ in drop(items, column.id, nil, board) }
              }
            }.padding(.vertical, 4)
          }
        }
      } else {
        Text("Open a Markdown Kanban board, or create one in the selected folder.")
        Button("Create Kanban board") { create() }
      }
      if let problem { Text(problem).foregroundStyle(.secondary) }
      Spacer(minLength: 0)
    }.padding(20).frame(minWidth: 640, idealWidth: 730, minHeight: 350)
    .onChange(of: session.textRevision, initial: true) { _, _ in refresh() }
  }

  private func refresh() {
    board = KanbanDocument(session.text); dragScope = UUID()
    selectedColumn = nil
  }
  private func create() {
    guard let vault = session.vault, session.save() else { return }
    do {
      let url = try NoteFiles.create(vault, in: session.folder ?? vault, name: "Kanban board", text: KanbanDocument.template)
      session.openLinkedPage(url); session.reload(); refresh()
    } catch { problem = error.localizedDescription }
  }
  @discardableResult private func apply(_ text: String, _ original: KanbanDocument) -> Bool {
    guard let note = session.note, session.applyArrangement(note: note, expected: original.source, replacement: text, undo: undo, actionName: "Edit Kanban board"), session.save() else {
      problem = session.error ?? "The board changed. Reopen the latest version before moving this card."
      return false
    }
    refresh(); problem = nil; return true
  }
  private func move(_ card: Int, to target: Int, before: Int? = nil, in board: KanbanDocument) {
    if let next = board.moving(card, to: target, before: before), next != board.source { _ = apply(next, board) }
  }
  private func drop(_ items: [String], _ column: Int, _ before: Int?, _ board: KanbanDocument) -> Bool {
    guard let token = items.first, token.hasPrefix(dragScope.uuidString + ":"),
          let card = Int(token.dropFirst(dragScope.uuidString.count + 1)) else { return false }
    move(card, to: column, before: before, in: board); return true
  }
}
