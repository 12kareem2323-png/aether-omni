import AppIntents

/// Siri obtains the words through its system dialog. Aether receives text
/// only. Keep microphone authorisation separate from Mac class recording.
struct CaptureNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Take a note"
    static let description = IntentDescription("Dictate or type a short note. Confirm it before saving.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Note", requestValueDialog: "What would you like to remember?")
    var words: String

    static var parameterSummary: some ParameterSummary {
        Summary("Save \(\.$words) in Aether")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let capture = try Capture(words)
        try await requestConfirmation(actionName: .add, dialog: "Save this note in Aether?")
        try await PocketBridge.shared.commit(capture)
        #if os(watchOS)
        return .result(dialog: "Saved on your watch. It will copy to Aether on your paired iPhone.")
        #else
        return .result(dialog: "Saved in Aether.")
        #endif
    }
}

struct CaptureTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task"
    static let description = IntentDescription("Add a new checkbox to Aether.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Task", requestValueDialog: "What do you need to do?")
    var words: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$words) as an Aether task")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let capture = try Capture(words, kind: .task)
        try await requestConfirmation(actionName: .add, dialog: "Add this task to Aether?")
        try await PocketBridge.shared.commit(capture)
        #if os(watchOS)
        return .result(dialog: "Task saved on your watch.")
        #else
        return .result(dialog: "Task added in Aether.")
        #endif
    }
}

/// Keep a dictated task out of Notes until the owner explicitly approves
/// that exact draft. An iPad review stays local, same as Quick capture.
#if os(iOS)
struct QueueTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Draft a task"
    static let description = IntentDescription("Keep a task in Review drafts until you approve it in Aether.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Task", requestValueDialog: "Which task should wait for review?")
    var words: String

    static var parameterSummary: some ParameterSummary {
        Summary("Queue \(\.$words) for review in Aether")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let capture = try Capture(words, kind: .task)
        try await requestConfirmation(actionName: .add, dialog: "Queue this draft for approval before adding it to Notes?")
        try await PocketBridge.shared.commit(capture, review: true)
        return .result(dialog: "Queued in Review drafts. Approve it there to add it to Notes.")
    }
}
#endif

// Keep each result builder explicit. Shortcut metadata is extracted at build
// time and must contain the phone-only draft phrase in a clean build.
#if os(iOS)
struct AetherShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureNoteIntent(),
                    phrases: ["Take a note in \(.applicationName)", "Capture a thought in \(.applicationName)"],
                    shortTitle: "Take a note", systemImageName: "square.and.pencil")
        AppShortcut(intent: CaptureTaskIntent(),
                    phrases: ["Add a task in \(.applicationName)", "Create a task in \(.applicationName)"],
                    shortTitle: "Add a task", systemImageName: "checklist")
        AppShortcut(intent: QueueTaskIntent(),
                    phrases: ["Draft a task in \(.applicationName)"],
                    shortTitle: "Draft a task", systemImageName: "checkmark.seal")
    }
}
#elseif os(watchOS)
struct AetherShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureNoteIntent(),
                    phrases: ["Take a note in \(.applicationName)", "Capture a thought in \(.applicationName)"],
                    shortTitle: "Take a note", systemImageName: "square.and.pencil")
        AppShortcut(intent: CaptureTaskIntent(),
                    phrases: ["Add a task in \(.applicationName)", "Create a task in \(.applicationName)"],
                    shortTitle: "Add a task", systemImageName: "checklist")
    }
}
#endif
