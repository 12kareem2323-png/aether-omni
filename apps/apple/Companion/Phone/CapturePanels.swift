import SwiftUI

struct QuickCapture: View {
    let bridge: PocketBridge
    var drafting = false
    let finished: (Bool) -> Void
    @State private var words = ""
    @State private var kind: Capture.Kind = .task
    @State private var askFirst = false
    private var review: Bool { drafting || askFirst }
    @State private var cancelling = false
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @StudioQuiet private var reduceMotion

    private var wordsLeft: Int { 2048 - words.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        Label("Task", systemImage: "checklist").tag(Capture.Kind.task)
                        Label("Note", systemImage: "text.alignleft").tag(Capture.Kind.note)
                    }.pickerStyle(.segmented)
                    TextField(kind == .task ? "What do you need to do?" : "Capture a thought",
                              text: $words, axis: .vertical)
                        .focused($focused).lineLimit(2...6)
                        .submitLabel(.return)
                        .accessibilityIdentifier("quick.words")
                } footer: {
                    if wordsLeft < 0 {
                        Text("This is too long for quick capture. Shorten it or use New note.").foregroundStyle(.red)
                    }
                }
                Section {
                    if drafting {
                        Label("Wait for approval", systemImage: "checkmark.seal")
                            .foregroundStyle(.secondary)
                    } else {
                        destination("Save now", icon: "square.and.arrow.down", pending: false)
                        destination("Review first", icon: isPad ? "checkmark.seal" : "applewatch", pending: true)
                    }
                } header: {
                    if !drafting { Text("When to add it") }
                } footer: {
                    if review {
                        Text(isPad ? "Queue a draft on this iPad. Approve or withdraw it in Review drafts."
                             : "Queue a draft for approval here or on your paired Apple Watch. It only becomes a note when you approve it.")
                    } else {
                        Text("Save straight to your notebook. Use the keyboard microphone to dictate.")
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(working)
            .navigationTitle(drafting ? "New draft" : "Quick capture").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") {
                    if words.isEmpty { dismiss() } else { cancelling = true }
                }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(review ? "Queue" : "Save") { save() }
                        .disabled(working || wordsLeft < 0 || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("quick.save")
                }
            }
            .confirmationDialog("Discard this capture?", isPresented: $cancelling, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep writing", role: .cancel) {}
            }
            .onAppear { focused = true }
            .interactiveDismissDisabled(working || !words.isEmpty)
        }.presentationDetents([.large])
    }

    private func destination(_ label: String, icon: String, pending: Bool) -> some View {
        let chosen = review == pending
        return Button {
            focused = false
            withAnimation(reduceMotion ? nil : StudioTiming.spring) {
                askFirst = pending
                error = nil
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(.tint).frame(width: 25)
                Text(label).foregroundStyle(.primary)
                Spacer()
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }.frame(minHeight: 38).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier(pending ? "quick.review" : "quick.direct")
    }

    private func save() {
        guard !working else { return }
        working = true
        let pending = review
        let input = words
        let captureKind = kind
        Task {
            defer { working = false }
            do {
                try await bridge.commit(Capture(input, kind: captureKind), review: pending)
                finished(pending)
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct ReviewInbox: View {
    let bridge: PocketBridge
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var withdrawing: Capture?
    @State private var composing = false

    var body: some View {
        NavigationStack {
            List {
                if bridge.state.reviews.isEmpty {
                    ContentUnavailableView {
                        Label("All caught up", systemImage: "checkmark.seal")
                    } description: {
                        Text("Keep a note or task here until you’re ready to add it to your notebook.")
                    } actions: {
                        newDraft.buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(bridge.state.reviews) { item in
                        Section(item.kind == .note ? "Note" : "Task") {
                            Text(item.text).textSelection(.enabled)
                            ViewThatFits {
                                HStack { buttons(item) }
                                VStack { buttons(item) }
                            }.disabled(busy)
                        }
                    }
                }
            }.navigationTitle("Review drafts")
                .toolbar {
                    if !bridge.state.reviews.isEmpty {
                        ToolbarItem(placement: .topBarLeading) { newDraft.labelStyle(.iconOnly) }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(busy) }
                }
                .interactiveDismissDisabled(busy)
                .sheet(isPresented: $composing) {
                    QuickCapture(bridge: bridge, drafting: true) { _ in composing = false }
                }
                .confirmationDialog("Withdraw this draft?", isPresented: Binding(
                    get: { withdrawing != nil }, set: { if !$0 { withdrawing = nil } }),
                    titleVisibility: .visible, presenting: withdrawing) { item in
                        Button("Withdraw draft", role: .destructive) { decide(item, approve: false) }
                        Button("Cancel", role: .cancel) {}
                    }
        }
    }

    private var newDraft: some View {
        Button("New draft", systemImage: "plus") { composing = true }
            .disabled(busy).accessibilityIdentifier("draft.new")
    }

    @ViewBuilder private func buttons(_ item: Capture) -> some View {
        Button("Approve", systemImage: "checkmark") { decide(item, approve: true) }
            .buttonStyle(.borderedProminent).accessibilityIdentifier("draft.approve")
        Button("Withdraw", role: .destructive) { withdrawing = item }
            .buttonStyle(.bordered).accessibilityIdentifier("draft.withdraw")
    }

    private func decide(_ item: Capture, approve: Bool) {
        busy = true
        Task {
            await bridge.decide(item, approve: approve)
            busy = false
            if bridge.state.reviews.isEmpty { dismiss() }
        }
    }
}

/// Device preferences also drive the UIKit editor when Settings is dismissed.
struct WritingPreferences: DynamicProperty {
    @AppStorage("aether.writing.correct") var correct = true
    @AppStorage("aether.writing.spelling") var spelling = true
    @AppStorage("aether.writing.predict") var predict = true
    @AppStorage("aether.writing.slash") var slash = true
    @AppStorage("aether.writing.lists") var lists = true
}

struct ConnectionGuide: View {
    @AppStorage("aether.mobile.motion") private var motion = true
    @Environment(\.accessibilityReduceMotion) private var systemQuiet
    private var writing = WritingPreferences()
    let bridge: PocketBridge
    @Binding var appearance: String
    @Environment(\.dismiss) private var dismiss
    private var isiPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(["Style", "System", "Light", "Dark"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented)
                    Toggle("Animations", isOn: $motion)
                        .accessibilityIdentifier("preferences.motion")
                    if systemQuiet {
                        Text("Reduce Motion is on in Settings. Aether will keep animations off.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Toggle("Check spelling", isOn: writing.$spelling)
                    Toggle("Auto-correction", isOn: writing.$correct)
                    Toggle("Inline predictions", isOn: writing.$predict)
                    Toggle("Continue lists on Return", isOn: writing.$lists)
                        .accessibilityIdentifier("preferences.lists")
                    Toggle("Slash commands", isOn: writing.$slash)
                        .accessibilityIdentifier("preferences.slash")
                } header: {
                    Text("Writing")
                } footer: {
                    Text("Predictions depend on your keyboard and language. Start a line with / to insert a block. Type /whiteboard and press Return to draw, then keep writing below it.")
                }
                Section("Ask Siri") {
                    Label("“Take a note in Aether”", systemImage: "waveform")
                    Label("“Add a task in Aether”", systemImage: "checklist")
                    Label("“Draft a task in Aether”", systemImage: "checkmark.seal")
                    Text("Speak when Siri asks, then confirm. Drafts wait in Review drafts until you approve them. You can also run these actions in Shortcuts.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Apple Watch") {
                    if isiPad {
                        Label("Pair with iPhone", systemImage: "applewatch")
                        Text("Watch captures go to the paired iPhone. Use Files or AirDrop to bring a copy to iPad.")
                    } else {
                        Label(bridge.reachable ? "Connected now" : bridge.paired ? "Paired" : "Waiting for Aether on Watch",
                              systemImage: "applewatch")
                        Text("Capture a note or task on your watch. Only drafts you mark for review go back to it. Your other notes stay here.")
                        Button("Sync now", systemImage: "arrow.triangle.2.circlepath") {
                            Task { await bridge.start() }
                        }
                    }
                }
                Section("Your files") {
                    Text("Aether stores Markdown in Files → Aether → Aether Notes on this device. Import makes a copy. Share a note to open it on another device.")
                    Text("For drawings, choose Share with drawings. On the other device, tap the ZIP in Files, then select Import note folder in Aether. Choose the folder containing the Markdown file and _assets.")
                }
            }.navigationTitle("Aether").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}
