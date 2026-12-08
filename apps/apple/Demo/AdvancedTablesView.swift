import SwiftUI

struct AdvancedTablesView: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let documentUndo: UndoManager?
  @Environment(\.dismiss) private var dismiss
  @State private var document: AdvancedTables?
  @State private var draft: AdvancedTables.Table?
  @State private var selectedTable = 0
  @State private var dirty = false
  @State private var message: String?
  @State private var reload = 0
  @FocusState private var focused: Cell?

  private struct Cell: Hashable { let row: Int; let column: Int }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Advanced Tables").font(.title2.bold()).accessibilityAddTraits(.isHeader)
      Text(session.title).foregroundStyle(.secondary).lineLimit(1)
      if let document, let table = draft {
        Picker("Table", selection: Binding(get: { selectedTable }, set: { select($0, from: document) })) {
          ForEach(document.tables.indices, id: \.self) { index in
            Text("\(index + 1). \(document.tables[index].title)").tag(index)
          }
          Text("New table at end of note").tag(document.tables.count)
        }.disabled(dirty)
        Divider()
        ScrollView([.horizontal, .vertical]) {
          LazyVStack(alignment: .leading, spacing: 5) {
            ForEach(0..<table.rowCount, id: \.self) { row in
              HStack(spacing: 6) {
                Text(row == 0 ? "Header" : String(row)).font(.caption)
                  .foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                ForEach(0..<table.columnCount, id: \.self) { column in
                  cell(table, row: row, column: column)
                }
              }
            }
          }.padding(.vertical, 4)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        HStack {
          Button("Add row", systemImage: "plus") {
            draft?.addRow()
            dirty = true
            focused = Cell(row: table.rowCount, column: focused?.column ?? 0)
          }
          Button("Add column", systemImage: "tablecells.badge.ellipsis") {
            let index = focused.map { $0.column + 1 } ?? table.columnCount
            draft?.addColumn(at: index)
            dirty = true
            focused = Cell(row: 0, column: index)
          }.help("Insert after the selected column, or at the end.")
          Spacer()
          Text("Tab for next cell · Return for next row").font(.caption).foregroundStyle(.secondary)
        }
      } else {
        ProgressView("Reading tables…").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      Divider()
      if let message {
        HStack {
          Text(message).font(.callout)
          Button("Reload note") { reload += 1 }
        }
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Apply to note") { apply() }
          .keyboardShortcut("s", modifiers: .command)
          .buttonStyle(.borderedProminent)
          .disabled(document == nil || (!dirty && selectedTable != document?.tables.count))
      }
    }
    .padding(20)
    .frame(minWidth: 560, idealWidth: 670, minHeight: 330, idealHeight: 430)
    .task(id: reload) {
      let source = session.text
      let parsed = await Task.detached(priority: .userInitiated) { AdvancedTables(source) }.value
      guard !Task.isCancelled else { return }
      document = parsed
      select(0, from: parsed)
    }
  }

  private func select(_ index: Int, from document: AdvancedTables) {
    selectedTable = index
    draft = index < document.tables.count ? document.tables[index] : document.newTable()
    focused = nil
    dirty = false
    message = nil
  }

  private func cell(_ table: AdvancedTables.Table, row: Int, column: Int) -> some View {
    let name = table.value(row: 0, column: column)
    let label = row == 0 ? "Header, column \(column + 1)" : "Row \(row), \(name.isEmpty ? "column \(column + 1)" : name)"
    return HStack(spacing: 4) {
      TextField(row == 0 ? "Heading" : "", text: Binding(
        get: { table.value(row: row, column: column) },
        set: { value in
          guard let current = draft, row < current.rowCount, column < current.columnCount else { return }
          draft?.set(value, row: row, column: column)
          dirty = true
        }))
        .font(row == 0 ? .body.weight(.semibold) : .body)
        .accessibilityLabel(label)
        .focused($focused, equals: Cell(row: row, column: column))
        .onKeyPress(keys: [.tab]) { press in
          guard press.modifiers.isSubset(of: [.shift]) else { return .ignored }
          let position = row * table.columnCount + column + (press.modifiers.contains(.shift) ? -1 : 1)
          guard position >= 0 else { return .ignored }
          let nextRow = position / table.columnCount
          if nextRow == table.rowCount { draft?.addRow(); dirty = true }
          focused = Cell(row: nextRow, column: position % table.columnCount)
          return .handled
        }
        .onSubmit {
          if row + 1 == table.rowCount { draft?.addRow(); dirty = true }
          focused = Cell(row: row + 1, column: column)
        }
      if row == 0 {
        Menu {
          ForEach(AdvancedTables.Alignment.allCases, id: \.self) { choice in
            Button {
              draft?.align(choice, column: column)
              dirty = true
            } label: {
              if table.alignment(column: column) == choice { Label(choice.rawValue, systemImage: "checkmark") }
              else { Text(choice.rawValue) }
            }
          }
        } label: { Image(systemName: "text.alignleft") }
        .fixedSize()
        .accessibilityLabel("Alignment for column \(column + 1)")
        .help("Column alignment")
      }
    }.frame(width: 176)
  }

  private func apply() {
    guard let document, let draft, let replacement = document.applying(draft, to: session.text),
      session.applyArrangement(note: note, expected: document.source, replacement: replacement,
                               undo: documentUndo, actionName: "Edit Table")
    else {
      message = "This note changed. Reload to work from its latest text."
      return
    }
    dismiss()
  }
}
