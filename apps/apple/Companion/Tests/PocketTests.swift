import Foundation
import Testing
#if os(watchOS)
@testable import AetherWatch
#elseif os(iOS)
@testable import Aether
#endif

struct PocketTests {
    let root: URL
    let phone: PocketStore
    let watch: PocketStore

    init() {
        let base = URL.temporaryDirectory.appending(path: UUID().uuidString)
        root = base
        phone = PocketStore(folder: base.appending(path: "Phone"), support: base.appending(path: "PhoneData"), role: .phone)
        watch = PocketStore(folder: base.appending(path: "Watch"), support: base.appending(path: "WatchData"), role: .watch)
    }

    @Test func deliverySurvivesRetryAndRestart() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let thought = try Capture("Check the free-body diagram ⚙️", kind: .task)
        try await watch.enqueue(thought)
        let restarted = PocketStore(folder: root.appending(path: "Watch"), support: root.appending(path: "WatchData"), role: .watch)
        let queued = try await restarted.state()
        #expect(queued.queued == [thought])
        let sent = try await restarted.packet()
        try await phone.receive(sent)
        try await phone.receive(sent)
        let docs = try await phone.list()
        #expect(docs.count == 1)
        let note = try #require(docs.first)
        #expect(note.text == "- [ ] Check the free-body diagram ⚙️\n")
        let revised = try await phone.update(note, text: "- [x] Checked\n")
        try await phone.receive(sent)
        let current = try await phone.open(note.url)
        #expect(current.text == revised.text)
        try await phone.move(note.url, toTrash: true)
        try await phone.receive(sent)
        let visible = try await phone.list()
        #expect(visible.isEmpty)
        let bin = try await phone.list(deleted: true)
        let stored = try #require(bin.first)
        try await phone.move(stored.url, toTrash: false)
        let restored = try await phone.open(note.url)
        #expect(restored.text == revised.text)
        let receipt = try await phone.packet()
        try await watch.receive(receipt)
        try await watch.receive(receipt)
        let status = try await watch.state()
        #expect(status.pendingCount == 0)
    }

    @Test func delayedApprovalCannotResurrectCancelledItem() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let item = try Capture("Verify the formula before adding it")
        try await phone.request(item)
        let earlier = try await phone.packet()
        try await watch.receive(earlier)
        try await watch.decide(item, approve: true)
        try await phone.decide(item, approve: false)
        try await phone.receive(watch.packet())
        try await watch.receive(phone.packet())
        try await watch.receive(earlier)
        let visible = try await phone.list()
        let state = try await watch.state()
        #expect(visible.isEmpty)
        #expect(state.reviews.isEmpty)
        #expect(state.pendingCount == 0)
    }

    @Test func onlyExplicitDraftCanBeApproved() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try await phone.create("Private notebook entry")
        let original = try Capture("Bring slide 15 to the lab")
        try await phone.request(original)
        let packet = try await phone.packet()
        let actual = try Transfer.read(packet, for: .watch)
        #expect(actual.written.isEmpty && actual.reviews == [original])
        try await watch.receive(packet)
        let wrong = try Capture("Bring slide 12 to the lab", id: original.id)
        await #expect(throws: PocketError.self) { try await watch.decide(wrong, approve: true) }
        try await watch.decide(original, approve: true)
        let chosen = try await watch.packet()
        try await phone.receive(chosen)
        try await phone.receive(chosen)
        let docs = try await phone.list()
        #expect(docs.count == 2)
        #expect(docs.contains { $0.text == original.markdown })
        let state = try await phone.state()
        #expect(state.reviews.isEmpty)
    }

    @Test func preserveExternalChangesAndRecoverDraft() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let raw = "---\r\ntitle: Lab\r\n---\r\n# 🧲\r\n\r\nPressure is 6 kPa.\r\n"
        let first = try await phone.create(raw)
        let disk = try Data(contentsOf: first.url)
        #expect(disk == Data(raw.utf8))
        try "External edit".write(to: first.url, atomically: true, encoding: .utf8)
        await #expect(throws: PocketError.self) { _ = try await phone.update(first, text: "My draft") }
        let safe = try await phone.open(first.url)
        #expect(safe.text == "External edit")
        let recovered = try await phone.create("My draft")
        #expect(first.url != recovered.url)
        let relative = try await phone.list()
        #expect(relative.count == 2)
    }

    @Test func cachedPickerMetadataDoesNotInvalidateSuccessiveReplacements() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await phone.create("First")
        let listing = try await phone.list()
        let row = try #require(listing.first)
        _ = try row.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let long = String(repeating: "Cafe\u{301} Δ 😊\r\n", count: 450)
        let second = try await phone.update(row, text: long)
        #expect(Data(second.text.utf8) == Data(long.utf8))
        let third = try await phone.update(second, text: "")
        #expect(third.text.isEmpty)
        try "Changed elsewhere".write(to: row.url, atomically: true, encoding: .utf8)
        let current = try await phone.open(row.url)
        #expect(current.text == "Changed elsewhere")
        await #expect(throws: PocketError.self) { _ = try await phone.update(third, text: "Stale") }
    }

    @Test func rejectsCorruptAndOverlongTransfers() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: PocketError.self) { try Capture("  \n") }
        #expect(throws: PocketError.self) { try Capture(String(repeating: "🧲", count: 513)) }
        await #expect(throws: (any Error).self) { _ = try await phone.receive(Data("Invalid".utf8)) }
        await #expect(throws: PocketError.self) { _ = try await phone.receive(Data(count: 65536)) }
        let sameSide = try await watch.packet()
        await #expect(throws: PocketError.self) { _ = try await watch.receive(sameSide) }
        let empty = try await phone.list()
        #expect(empty.isEmpty)
    }

    @Test func syncDeliversMoreThanOnePacket() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for i in 1...18 { try await watch.enqueue(Capture("Lab task \(i)")) }
        for _ in 0..<3 {
            try await phone.receive(watch.packet())
            try await watch.receive(phone.packet())
        }
        let docs = try await phone.list()
        let state = try await watch.state()
        #expect(docs.count == 18)
        #expect(Set(docs.map(\.title)).count == 18)
        #expect(state.queued.isEmpty)
    }
}

extension PocketTests {
    @Test func changedCaptureCannotReuseAReceipt() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try Capture("Read page 42")
        let second = try Capture("Read page 45", id: first.id)
        try await watch.enqueue(first)
        let queued = try await watch.state()
        try await watch.enqueue(first)
        await #expect(throws: PocketError.self) { try await watch.enqueue(second) }
        #expect(try await watch.state().revision == queued.revision)
        let transfer = try await watch.packet()
        try await phone.receive(transfer)
        let saved = try await phone.state()
        try await phone.receive(transfer)
        #expect(try await phone.state().revision == saved.revision)
        let invalid = try Transfer(version: 1, role: .watch, instance: queued.instance,
                                   revision: queued.revision + 1, written: [second], approvals: [], reviews: [], receipts: []).encoded()
        await #expect(throws: PocketError.self) { _ = try await phone.receive(invalid) }
        #expect(try await phone.list().map(\.text) == [first.markdown])
    }

    @Test func staleApprovalDoesNotPartiallyApplyPacket() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let task = try Capture("Check equation 12", kind: .task)
        let old = try Capture("Check equation 14", kind: .task, id: task.id)
        let safe = try Capture("Independent note")
        try await phone.request(task)
        let invalid = try Transfer(version: 1, role: .watch, instance: UUID(), revision: 1,
                                   written: [safe], approvals: [old.approval], reviews: [], receipts: []).encoded()
        await #expect(throws: PocketError.self) { _ = try await phone.receive(invalid) }
        let current = try await phone.state()
        #expect(current.receipts.isEmpty && current.reviews == [task])
        #expect(try await phone.list().isEmpty)
        let collision = try Transfer(version: 1, role: .watch, instance: UUID(), revision: 1,
                                     written: [task], approvals: [task.approval], reviews: [], receipts: []).encoded()
        #expect(throws: PocketError.self) { _ = try Transfer.read(collision, for: .phone) }
        try await phone.decide(task, approve: false)
        await #expect(throws: PocketError.self) { try await phone.request(old) }
    }

    @Test func outOfOrderAndOverflowingReceiptWindow() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let firstPhoneState = try await phone.packet()
        for i in 1...100 { try await watch.enqueue(Capture("Observation \(i)")) }
        let early = try await watch.packet()
        for _ in 0..<13 {
            let send = try await watch.packet()
            try await phone.receive(send)
            try await phone.receive(send)
            let reply = try await phone.packet()
            try await watch.receive(reply)
            try await watch.receive(firstPhoneState)
        }
        try await phone.receive(early)
        #expect(try await phone.list().count == 100)
        #expect(try await phone.state().receipts.count == 64)
        #expect(try await watch.state().pendingCount == 0)
    }

    @Test func noSymlinkIsFollowed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try await phone.create("Source")
        let link = file.url.deletingLastPathComponent().appending(path: "Other.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file.url)
        await #expect(throws: PocketError.self) { _ = try await phone.open(link) }
        #expect(try await phone.list().count == 1)
        #expect(try await phone.open(file.url).text == "Source")
    }
}
