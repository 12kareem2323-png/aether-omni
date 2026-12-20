import SwiftUI

/// Keep the two shortcuts in the same row as Class. A tap on a utility
/// button must never also trigger the class composer on compact iPhones.
struct ClassCard: View {
    let studio: StudyStudio
    let start: () -> Void
    let lab: () -> Void
    let change: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @StudioQuiet private var still
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: start) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Image(systemName: "graduationcap.fill")
                        Text("Quick Class").font(.system(.title3, design: studio.design, weight: studio.weight))
                        Image(systemName: "arrow.up.right").font(.caption.bold())
                    }
                    Text("Start with a template").font(.footnote)
                }
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(studio.ink).padding(15)
                .background(studio == .blue ? Color.clear : studio.canvas.opacity(0.93),
                            in: .rect(cornerRadius: studio.radius - 2))
                .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(StudioPress())
            .accessibilityLabel("Quick Class")
            .accessibilityHint("Start a class page with headings and a checklist.")
            .accessibilityIdentifier("library.class")
            .keyboardShortcut("n", modifiers: [.command, .shift])
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { lesson; Spacer(minLength: 0); switcher }
                VStack(alignment: .leading, spacing: 2) { lesson; switcher }
            }
            .padding(.horizontal, 14).padding(.vertical, 2)
            .background(studio.card)
            .foregroundStyle(studio.ink)
        }
        .background { StudioPanorama(studio: studio) }
        .clipShape(.rect(cornerRadius: studio.radius))
        .overlay {
            RoundedRectangle(cornerRadius: studio.radius).strokeBorder(studio.outline)
                .allowsHitTesting(false)
        }
    }
    private var lesson: some View {
        Button(action: lab) {
            Label("Beam lab", systemImage: "ruler")
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(studio.interactive, in: Capsule())
                .overlay { Capsule().strokeBorder(studio.outline) }
                .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(StudioPress()).font(.subheadline.weight(.medium))
            .accessibilityIdentifier("library.beam")
    }
    private var switcher: some View {
        Button(action: change) {
            HStack(spacing: 6) {
                Image(systemName: studio.opposite.symbol)
                    .symbolEffect(.bounce, value: studio).symbolEffectsRemoved(still)
                Text(studio.opposite.rawValue)
            }.fixedSize(horizontal: !size.isAccessibilitySize, vertical: true)
                .frame(minHeight: 44).contentShape(Rectangle())
        }.font(.footnote.weight(.medium)).buttonStyle(StudioPress())
            .accessibilityLabel("Switch to " + studio.opposite.rawValue)
            .accessibilityIdentifier("library.studio")
    }
}

struct NewClass: View {
    let start: (String) async -> Bool
    @State private var subject = ""
    @State private var busy = false
    @State private var failed = false
    @FocusState private var focus: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Class or topic", text: $subject)
                        .accessibilityIdentifier("class.subject")
                        .focused($focus).submitLabel(.go).onSubmit(create)
                } footer: {
                    Text("Leave this blank to use today’s date.")
                }
                Section("Your page") {
                    Label("Key ideas", systemImage: "lightbulb")
                    Label("Questions", systemImage: "questionmark.bubble")
                    Label("Next actions", systemImage: "checklist")
                }.foregroundStyle(.primary)
                if failed {
                    Text("Couldn’t make the class page. Your title is still here.").foregroundStyle(.red)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Quick Class").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start", action: create).disabled(busy).accessibilityIdentifier("class.start")
                }
            }
            .interactiveDismissDisabled(busy || !subject.isEmpty)
            .onAppear { focus = true }
        }
    }
    private func create() {
        guard !busy else { return }
        busy = true
        let name = subject
        Task {
            if await start(name) { dismiss() } else { failed = true }
            busy = false
        }
    }
}
