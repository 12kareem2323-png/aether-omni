import SwiftUI

struct DailyNotesCalendarView: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @State private var selection = Date.now
  @State private var calendar: DailyNotesCalendar?
  @State private var problem: String?

  private var selectedPath: String? {
    guard let calendar else { return nil }
    return calendar.page(for: selection).pathComponents.dropFirst(calendar.vault.pathComponents.count).joined(separator: "/")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Daily notes", systemImage: "calendar").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      DatePicker("Day", selection: $selection, displayedComponents: .date)
        .datePickerStyle(.graphical).labelsHidden().accessibilityLabel("Daily note date")
        .frame(maxWidth: .infinity)
      if let selectedPath {
        Label(selectedPath, systemImage: "doc.text").font(.callout)
          .foregroundStyle(.secondary).lineLimit(2)
      }
      if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
      HStack {
        Button("Today") { selection = .now }
        Spacer()
        Button(existingPage ? "Open daily note" : "Create daily note") { openPage() }
          .keyboardShortcut(.defaultAction).disabled(calendar == nil)
      }
    }.padding(22).frame(width: 360)
    .onAppear {
      guard let vault = session.vault else { return }
      do { calendar = try DailyNotesCalendar(vault: vault) }
      catch { problem = error.localizedDescription }
    }
  }

  private var existingPage: Bool {
    guard let url = calendar?.page(for: selection) else { return false }
    return FileManager.default.fileExists(atPath: url.path)
  }

  private func openPage() {
    guard let calendar, session.vault == calendar.vault else { return }
    guard session.save() else { problem = session.error; return }
    do {
      let url = try calendar.openOrCreate(selection)
      session.openLinkedPage(url)
      guard session.note == url else { problem = session.error; return }
      session.reload()
      dismiss()
    } catch { problem = error.localizedDescription }
  }
}
