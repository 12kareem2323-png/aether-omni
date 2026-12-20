import SwiftUI

@main
struct AetherWatchApp: App {
    @Environment(\.scenePhase) private var phase
    private let bridge = PocketBridge.shared

    var body: some Scene {
        WindowGroup {
            WristInbox(bridge: bridge)
                .task { await bridge.start() }
                .onChange(of: phase) { _, next in
                    if next == .active { Task { await bridge.start() } }
                }
        }
    }
}

private struct WristInbox: View {
    @Bindable var bridge: PocketBridge
    @State private var capture: Capture.Kind?
    @State private var confirmation = ""
    @State private var saveCount = 0
    @Environment(\.accessibilityReduceMotion) private var systemQuiet
    @AppStorage("aether.watch.motion") private var motion = true
    @State private var saving = false

    private var drafts: [Capture] {
        bridge.state.reviews.filter { !bridge.state.approvals.contains($0.approval) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { capture = .note } label: {
                        Label("Take a note", systemImage: "square.and.pencil")
                            .font(.headline).foregroundStyle(.cyan)
                    }
                    .accessibilityIdentifier("watch.note")
                    Button { capture = .task } label: {
                        Label("Add task", systemImage: "checklist").foregroundStyle(.mint)
                    }
                    .accessibilityIdentifier("watch.task")
                } footer: {
                    if !confirmation.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolEffect(.bounce, value: saveCount).symbolEffectsRemoved(systemQuiet || !motion)
                                .accessibilityHidden(true)
                            Text(confirmation)
                        }.foregroundStyle(.mint).accessibilityElement(children: .combine)
                            .accessibilityIdentifier("watch.confirmation")
                    }
                }
                if !drafts.isEmpty {
                    Section("Review") {
                        ForEach(drafts) { draft in
                            NavigationLink {
                                ReviewCapture(item: draft, bridge: bridge)
                            } label: {
                                Label(draft.text, systemImage: draft.kind == .task ? "checklist" : "doc.text")
                                    .lineLimit(2)
                            }
                            .accessibilityIdentifier("watch.draft")
                        }
                    }
                }
                Section {
                    Button {
                        Task {
                            saving = true
                            await bridge.start()
                            saving = false
                        }
                    } label: {
                        HStack {
                            if saving { ProgressView().controlSize(.mini) }
                            else { Image(systemName: bridge.reachable ? "iphone" : "arrow.triangle.2.circlepath") }
                            if bridge.state.pendingCount > 0 {
                                Text("\(bridge.state.pendingCount) waiting")
                            } else {
                                Text(bridge.reachable ? "Connected" : "Sync now")
                            }
                        }
                    }.disabled(saving).accessibilityIdentifier("watch.sync")
                } footer: {
                    if bridge.phoneNeedsUnlock {
                        Text("Unlock your iPhone once after restarting, then open Aether. Captures stay on this watch until they arrive.")
                    } else if bridge.state.pendingCount > 0 {
                        Text("Saved on this watch. Open Aether on iPhone to sync.")
                    } else if !bridge.paired {
                        Text("Install Aether on the paired iPhone to send captures.")
                    }
                }
                if !bridge.state.recent.isEmpty {
                    Section("Recent") {
                        ForEach(bridge.state.recent) { item in
                            NavigationLink {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(item.text)
                                        Text(item.created.formatted(date: .abbreviated, time: .shortened))
                                            .font(.footnote).foregroundStyle(.secondary)
                                        if bridge.state.queued.contains(where: { $0.id == item.id }) {
                                            Text("Waiting for iPhone").font(.footnote)
                                        }
                                    }
                                }.navigationTitle("Capture")
                            } label: {
                                Text(item.text).lineLimit(2)
                            }
                        }
                    }
                }
                Section {
                    Toggle("Animations", isOn: $motion)
                        .accessibilityIdentifier("watch.motion")
                    Text("Ask Siri to “Take a note in Aether” or “Add a task in Aether”.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Aether")
            .sensoryFeedback(.success, trigger: saveCount)
            .sheet(isPresented: Binding(get: { capture != nil }, set: { if !$0 { capture = nil } })) {
                if let kind = capture {
                    WristComposer(kind: kind, bridge: bridge) {
                        saveCount &+= 1
                        confirmation = kind == .task ? "Task saved" : "Note saved"
                        capture = nil
                    }
                }
            }
            .alert("Sync", isPresented: Binding(get: { bridge.warning != nil }, set: { if !$0 { bridge.warning = nil } })) {
                Button("OK") { bridge.warning = nil }
            } message: { Text(bridge.warning ?? "") }
        }
    }
}

private struct WristComposer: View {
    let kind: Capture.Kind
    let bridge: PocketBridge
    let finished: () -> Void
    // Drive the real Save button in Simulator without depending on the
    // system keyboard or dictation. Both flags are required. The UI fixture
    // uses a fresh temporary store and never activates WatchConnectivity.
    @State private var text: String = {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-AetherUIFixture") && args.contains("-AetherWristPrefill") {
            return "Review the support reactions"
        }
        #endif
        return ""
    }()
    @State private var saving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 9) {
                    TextField("Speak or type", text: $text)
                        .accessibilityIdentifier("watch.words")
                    if !text.isEmpty { Text(text).frame(maxWidth: .infinity, alignment: .leading) }
                    if let error { Text(error).font(.footnote).foregroundStyle(.orange) }
                    Button("Save", systemImage: "checkmark") {
                        guard !saving else { return }
                        saving = true
                        Task {
                            defer { saving = false }
                            do {
                                let item = try Capture(text, kind: kind)
                                try await bridge.commit(item)
                                finished()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                    .buttonStyle(.borderedProminent).tint(.teal)
                    .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("watch.save")
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
            }
            .navigationTitle(kind == .task ? "Task" : "Note")
            .interactiveDismissDisabled(saving || !text.isEmpty)
        }
    }
}

private struct ReviewCapture: View {
    let item: Capture
    let bridge: PocketBridge
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        ScrollView {
            Text(item.text).frame(maxWidth: .infinity, alignment: .leading)
            Text(item.kind == .task ? "Add to iPhone as a task?" : "Add to iPhone as a note?")
                .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 5)
            if bridge.state.reviews.contains(where: { $0.approval == item.approval }) {
                Button("Approve", systemImage: "checkmark") {
                    saving = true
                    Task {
                        await bridge.decide(item, approve: true)
                        saving = false
                        if bridge.warning == nil { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent).tint(.teal).disabled(saving)
                .accessibilityIdentifier("watch.approve")
                Button("Later") { dismiss() }.disabled(saving)
            } else {
                Text("Already reviewed or withdrawn.").font(.footnote)
            }
        }.navigationTitle("Review")
    }
}
