import SwiftUI

struct ClaudianView: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @Environment(\.dismiss) private var dismiss
  @State private var scope: ClaudianScope?
  @State private var section: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Claudian · Ask this note", systemImage: "text.bubble").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text(session.title).font(.headline)
      if let scope {
        Picker("Source", selection: $section) {
          Text("Whole note").tag(Int?.none)
          ForEach(scope.sections) { heading in
            Text(heading.heading).tag(Optional(heading.id))
          }
        }
        Divider()
        ScrollView {
          AssistantPanel(text: scope.source(section: section), showsTitle: false)
            .id(section).frame(maxWidth: .infinity, alignment: .leading)
        }
      } else { ProgressView("Reading this note…") }
    }.padding(20).frame(minWidth: 470, idealWidth: 530, minHeight: 350)
    .task(id: session.textRevision) {
      let draft = session.text
      scope = nil; section = nil
      let result = await Task.detached(priority: .utility) { ClaudianScope(draft) }.value
      if !Task.isCancelled { scope = result }
    }
    .onChange(of: session.note) { _, next in if next != note { dismiss() } }
  }
}
