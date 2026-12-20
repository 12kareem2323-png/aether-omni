import SwiftUI

private actor TaskLookup {
    static let shared = TaskLookup()
    func find(_ source: String, query: String, limit: Int) -> [TaskLine] {
        NoteSyntax.taskLines(in: source, limit: limit, matching: query)
    }
}

private struct TaskRequest: Equatable {
    let query: String
    let limit: Int
    let version: UInt64
    let retry: Int
}

/// Show actionable Markdown checkboxes without turning the page into a
/// separate task database. A mark changes exactly one UTF-16 character.
struct TaskPanel: View {
    let tools: EditTools
    let draft: Draft
    @State private var rows: [TaskLine] = []
    @State private var limit = 100
    @State private var changed = false
    @State private var retry = 0
    @State private var displayed: TaskRequest?
    private var request: TaskRequest {
        TaskRequest(query: query, limit: limit, version: draft.revision, retry: retry)
    }
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let visible = rows.prefix(limit)
                if changed {
                    Label("The note changed. Check the refreshed tasks and try again.", systemImage: "arrow.clockwise")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section {
                    if !visible.isEmpty {
                        TaskProgress(completed: visible.count(where: { $0.done }),
                                     total: visible.count, partial: rows.count > limit,
                                     filtered: !query.isEmpty)
                    }
                    ForEach(visible) { item in
                        HStack(spacing: 12) {
                            Button {
                                changed = tools.view?.toggle(item) != true
                                if changed { retry += 1 }
                                else { Task { await draft.save() } }
                            } label: {
                                HStack(alignment: .center, spacing: 12) {
                                    StudioCheckmark(checked: item.done).font(.title2)
                                    Text(item.label).strikethrough(item.done)
                                        .foregroundStyle(item.done ? .secondary : .primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel(item.label)
                            .accessibilityValue(item.done ? "Completed" : "Open")
                            .accessibilityHint(item.done ? "Reopen task" : "Complete task")
                            .accessibilityIdentifier("editor.task.toggle")
                            Button {
                                tools.jumpAfterDismiss = item
                                dismiss()
                            } label: {
                                Image(systemName: "arrow.up.forward.square")
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("Go to \(item.label)")
                            .accessibilityIdentifier("editor.task.go")
                        }.buttonStyle(.plain)
                    }
                } footer: {
                    if let error = draft.error { Text(error).foregroundStyle(.orange) }
                }
                if displayed != request {
                    ProgressView("Finding tasks")
                } else if rows.count > limit {
                    Button("Show more tasks") { limit += 100 }
                } else if visible.isEmpty {
                    ContentUnavailableView(query.isEmpty ? "No tasks here" : "No matching tasks", systemImage: "checklist")
                }
            }
            .searchable(text: $query, prompt: "Find a task")
            .navigationTitle("Tasks in this note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("editor.tasks.done")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: query) { _, _ in limit = 100 }
        .task(id: request) {
            let target = request
            if let displayed, displayed.query != target.query, !target.query.isEmpty {
                do { try await Task.sleep(for: .milliseconds(115)) } catch { return }
            }
            let source = tools.view?.textStorage.string ?? ""
            let page = await TaskLookup.shared.find(source, query: target.query, limit: target.limit + 1)
            guard !Task.isCancelled, target == request else { return }
            rows = page
            displayed = target
        }
    }
}

private struct TaskProgress: View {
    let completed: Int
    let total: Int
    let partial: Bool
    let filtered: Bool

    var caption: String {
        if filtered { return partial ? "First matches" : "Matching tasks" }
        return partial ? "First tasks" : "Tasks complete"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text("\(completed) / \(total)")
                    .modifier(StudioDigits(value: completed))
                    .fontWeight(.medium)
                    .layoutPriority(1)
            }.font(.subheadline)
            StudioMeter(fraction: Double(completed) / Double(max(1, total)), tint: .accentColor)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue("\(completed) of \(total) complete")
        .accessibilityIdentifier("editor.tasks.progress")
    }
}
