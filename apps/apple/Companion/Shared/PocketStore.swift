import CryptoKit
import Darwin
import Foundation

/// The wire format contains explicit captures only. A document library never travels to the watch.
struct Capture: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case note, task }
    let id: UUID
    let kind: Kind
    let text: String
    let created: Date

    init(_ input: String, kind: Kind = .note, id: UUID = UUID(), created: Date = .now) throws {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw PocketError.empty }
        guard clean.utf8.count <= 2048, !clean.unicodeScalars.contains(where: {
            $0.value < 32 && ![9, 10, 13].contains($0.value)
        }) else { throw PocketError.shorter }
        self.id = id
        self.kind = kind
        self.text = clean
        self.created = created
    }

    var approval: Approval {
        let bytes = Data((kind.rawValue + "\n" + text).utf8)
        return Approval(id: id, contentHash: Data(SHA256.hash(data: bytes)))
    }

    var markdown: String {
        if kind == .task {
            return "- [ ] " + text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .joined(separator: "\n      ") + "\n"
        }
        return text + "\n"
    }

    func validate() throws {
        let copy = try Capture(text, kind: kind, id: id, created: created)
        guard copy.text.utf8.elementsEqual(text.utf8), created.timeIntervalSince1970.isFinite else {
            throw PocketError.invalid
        }
    }
}

struct Approval: Codable, Equatable, Sendable {
    let id: UUID
    let contentHash: Data
}

enum PocketError: LocalizedError {
    case largeSketch
    case empty, shorter, invalid, changed, large, review, pending, unreadable, unsupported, storage
    var errorDescription: String? {
        switch self {
        case .empty: "Type or dictate a few words first."
        case .shorter: "Use a shorter capture of up to 2 KB. For longer text, create a full note."
        case .invalid: "This capture could not be verified. The original is still on the sending device."
        case .changed: "The file changed in Files. Keep your writing as a separate note or reload the saved version."
        case .largeSketch: "Keep each sketch under 32 MB. Try a second drawing for the remaining strokes."
        case .large: "This file exceeds the 8 MB mobile editing limit."
        case .review: "That draft has changed or was already reviewed. Refresh the list."
        case .pending: "Review a pending draft before adding another."
        case .unreadable: "This file is unavailable or is not UTF-8 Markdown."
        case .unsupported: "This file isn’t a plain Markdown or text document."
        case .storage: "Aether couldn’t save that change. Check available storage and try again."
        }
    }
}

struct PocketNote: Identifiable, Equatable, Sendable {
    let url: URL
    let text: String
    let modified: Date
    var id: URL { url }
    /// A page preview is capped in bytes. A split UTF-8 character in the preview
    /// is never reused to save a file, move a caret or perform a full-text match.
    var needsFullRead = false
    var byteCount = 0

    var title: String {
        let first = text.split(maxSplits: 1, whereSeparator: \.isNewline).first ?? ""
        if first.hasPrefix("![Sketch](_assets/sketch-") && first.hasSuffix(".png)") { return "Sketch" }
        let chars = first.trimmingCharacters(in: .whitespaces)
        if chars.isEmpty { return "Untitled" }
        for prefix in ["- [ ] ", "- [x] ", "- [X] ", "### ", "## ", "# "] where chars.hasPrefix(prefix) {
            let t = chars.dropFirst(prefix.count)
            return t.isEmpty ? "Untitled" : String(t.prefix(100))
        }
        return String(chars.prefix(100))
    }
    var excerpt: String {
        let lines = text.split(maxSplits: 4, whereSeparator: \.isNewline).dropFirst().prefix(2)
        return String(lines.map { row in
            row.hasPrefix("![Sketch](_assets/sketch-") && row.hasSuffix(".png)") ? "Drawing" : String(row)
        }.joined(separator: " · ").prefix(155))
    }
    var isTask: Bool { text.hasPrefix("- [ ] ") || checked }
    var checked: Bool { text.hasPrefix("- [x] ") || text.hasPrefix("- [X] ") }
}

struct Transfer: Codable, Sendable {
    enum Role: String, Codable, Sendable { case phone, watch }
    let version: Int
    let role: Role
    let instance: UUID
    let revision: UInt64
    let written: [Capture]
    let approvals: [Approval]
    let reviews: [Capture]
    let receipts: [UUID]

    static let maxBytes = 56 * 1024
    func encoded() throws -> Data {
        let bytes = try PropertyListEncoder().encode(self)
        guard bytes.count <= Self.maxBytes else { throw PocketError.invalid }
        return bytes
    }

    static func read(_ bytes: Data, for local: Role) throws -> Self {
        guard !bytes.isEmpty, bytes.count <= maxBytes else { throw PocketError.invalid }
        let data = try PropertyListDecoder().decode(Self.self, from: bytes)
        guard data.version == 1, data.role != local, data.written.count <= 8,
              data.approvals.count <= 8, data.reviews.count <= 8, data.receipts.count <= 64,
              data.approvals.allSatisfy({ $0.contentHash.count == 32 }),
              Set(data.reviews.map(\.id)).count == data.reviews.count,
              Set(data.written.map(\.id)).count == data.written.count,
              Set(data.approvals.map(\.id)).count == data.approvals.count,
              Set(data.receipts).count == data.receipts.count,
              Set(data.written.map(\.id)).isDisjoint(with: Set(data.approvals.map(\.id))) else { throw PocketError.invalid }
        if local == .phone {
            guard data.reviews.isEmpty, data.receipts.isEmpty else { throw PocketError.invalid }
        } else {
            guard data.written.isEmpty, data.approvals.isEmpty else { throw PocketError.invalid }
        }
        for item in data.written + data.reviews { try item.validate() }
        return data
    }
}

struct PocketState: Codable, Sendable {
    var instance = UUID()
    var revision: UInt64 = 0
    var remote: UUID?
    var remoteRevision: UInt64 = 0
    var reviews: [Capture] = []
    var queued: [Capture] = []
    var approvals: [Approval] = []
    var recent: [Capture] = []
    var receipts: [UUID] = []
    var pendingCount: Int { queued.count + approvals.count }

    mutating func remember(_ id: UUID) {
        receipts.removeAll { $0 == id }
        receipts.append(id)
        if receipts.count > 64 { receipts.removeFirst(receipts.count - 64) }
    }
}

/// Actor isolation serialises editor, Siri and WatchConnectivity calls within this
/// target. Plain UTF-8 files live in Documents. Delivery receipts stay private.
actor PocketStore {
    static let live: PocketStore = {
        #if os(watchOS)
        let role = Transfer.Role.watch
        #else
        let role = Transfer.Role.phone
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-AetherUIFixture") {
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            return PocketStore(folder: url.appending(path: "Notes"), support: url.appending(path: "Support"), role: role)
        }
        #endif
        return PocketStore(folder: URL.documentsDirectory.appending(path: "Aether Notes"),
                           support: URL.applicationSupportDirectory.appending(path: "Capture"), role: role)
    }()

    let folder: URL
    private let support: URL
    let role: Transfer.Role
    private let files = FileManager.default
    nonisolated static let limit = 8 * 1024 * 1024
    private var outbox: URL { support.appending(path: "Delivery.plist") }
    private var bin: URL { support.appending(path: "Recently Deleted") }
    private var receipts: URL { support.appending(path: "Receipts") }

    init(folder: URL, support: URL, role: Transfer.Role) {
        self.folder = folder
        self.support = support
        self.role = role
    }

    private func ensure(_ location: URL) throws {
        try files.createDirectory(at: location, withIntermediateDirectories: true)
        let info = try location.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard info.isSymbolicLink != true && info.isDirectory == true else { throw PocketError.invalid }
    }

    private func valid(_ url: URL, in directory: URL) throws {
        guard url.isFileURL, url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path,
              url.pathExtension.lowercased() == "md",
              !url.lastPathComponent.hasPrefix(".") else { throw PocketError.invalid }
        if let info = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), info.isSymbolicLink == true {
            throw PocketError.invalid
        }
    }

    /// The URL returned by Files or a previous enumeration may carry cached
    /// size and date values even after an atomic replacement. Check the open
    /// descriptor and reject short, modified or replaced reads.
    static func readFile(_ url: URL, limit: Int) throws -> (data: Data, modified: Date) {
        guard url.isFileURL else { throw PocketError.invalid }
        let descriptor = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard descriptor >= 0 else {
            if errno == ENOENT { throw CocoaError(.fileReadNoSuchFile) }
            if errno == ELOOP { throw PocketError.invalid }
            throw PocketError.unreadable
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw PocketError.invalid
        }
        guard info.st_size >= 0, info.st_size <= limit else { throw PocketError.large }
        let bytes = try handle.read(upToCount: Int(info.st_size) + 1) ?? Data()
        var current = stat()
        let same = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return lstat(path, &current) == 0
        }
        guard same, bytes.count == info.st_size, info.st_size == current.st_size,
              info.st_dev == current.st_dev, info.st_ino == current.st_ino,
              info.st_mtimespec.tv_sec == current.st_mtimespec.tv_sec,
              info.st_mtimespec.tv_nsec == current.st_mtimespec.tv_nsec else { throw PocketError.changed }
        let timestamp = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000
        return (bytes, Date(timeIntervalSince1970: timestamp))
    }

    func read(_ url: URL) throws -> PocketNote {
        let result = try Self.readFile(url, limit: Self.limit)
        guard let text = String(data: result.data, encoding: .utf8) else { throw PocketError.unreadable }
        return PocketNote(url: url, text: text, modified: result.modified)
    }

    /// Small previews only. Reading the full library into a SwiftUI list would
    /// make large imported course folders unusable.
    func list(deleted: Bool = false) throws -> [PocketNote] {
        let directory = deleted ? bin : folder
        try ensure(directory)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
        let all = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        var notes: [PocketNote] = []
        for url in all where url.pathExtension.lowercased() == "md" {
            try Task.checkCancellation()
            let values = try? url.resourceValues(forKeys: keys)
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let modified = values?.contentModificationDate ?? .distantPast
            let text: String
            if let stream = try? FileHandle(forReadingFrom: url) {
                defer { try? stream.close() }
                let sample = try stream.read(upToCount: 1536) ?? Data()
                text = String(decoding: sample, as: UTF8.self)
            } else {
                text = url.deletingPathExtension().lastPathComponent
            }
            let count = values?.fileSize ?? Int.max
            notes.append(.init(url: url, text: text, modified: modified, needsFullRead: count > 1536, byteCount: count))
        }
        return notes.sorted { $0.modified == $1.modified ? $0.url.path < $1.url.path : $0.modified > $1.modified }
    }

    func open(_ url: URL) throws -> PocketNote {
        try ensure(folder)
        try valid(url, in: folder)
        return try read(url)
    }

    func searchText(_ url: URL, deleted: Bool) throws -> String {
        let directory = deleted ? bin : folder
        try ensure(directory)
        try valid(url, in: directory)
        return try read(url).text
    }

    private func noteURL(_ id: UUID) -> URL { folder.appending(path: id.uuidString + ".md") }

    @discardableResult
    func create(_ text: String, id: UUID = UUID()) throws -> PocketNote {
        guard text.utf8.count <= Self.limit else { throw PocketError.large }
        try ensure(folder)
        let url = noteURL(id)
        guard !files.fileExists(atPath: url.path) else { throw PocketError.changed }
        let scratch = folder.appending(path: ".capture-" + UUID().uuidString)
        defer { try? files.removeItem(at: scratch) }
        try Data(text.utf8).write(to: scratch, options: [.withoutOverwriting])
        try files.moveItem(at: scratch, to: url)
        return try read(url)
    }

    func update(_ snapshot: PocketNote, text: String) throws -> PocketNote {
        guard text.utf8.count <= Self.limit else { throw PocketError.large }
        try ensure(folder)
        let url = snapshot.url
        try valid(url, in: folder)
        var result: Result<PocketNote, Error>?
        var failure: NSError?
        let coordination = NSFileCoordinator(filePresenter: nil)
        coordination.coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { localURL in
            result = Result {
                let existing = try read(localURL)
                guard existing.text.utf8.elementsEqual(snapshot.text.utf8) else { throw PocketError.changed }
                if !text.utf8.elementsEqual(existing.text.utf8) {
                    try Data(text.utf8).write(to: localURL, options: .atomic)
                }
                return try read(localURL)
            }
        }
        if let failure { throw failure }
        guard let result else { throw PocketError.storage }
        return try result.get()
    }

    func move(_ url: URL, toTrash: Bool) throws {
        try ensure(folder)
        try ensure(bin)
        try valid(url, in: toTrash ? folder : bin)
        let dest = (toTrash ? bin : folder).appending(path: url.lastPathComponent)
        guard !files.fileExists(atPath: dest.path) else { throw PocketError.changed }
        try files.moveItem(at: url, to: dest)
    }

    func state() throws -> PocketState {
        try ensure(support)
        guard files.fileExists(atPath: outbox.path) else {
            var initial = PocketState()
            try persist(&initial)
            return initial
        }
        return try PropertyListDecoder().decode(PocketState.self, from: Data(contentsOf: outbox))
    }

    private func persist(_ state: inout PocketState) throws {
        guard state.revision < UInt64.max else { throw PocketError.invalid }
        state.revision += 1
        try PropertyListEncoder().encode(state).write(to: outbox, options: .atomic)
    }

    func enqueue(_ item: Capture) throws {
        try item.validate()
        if role == .phone {
            try create(item.markdown, id: item.id)
        } else {
            var value = try state()
            if let previous = value.queued.first(where: { $0.id == item.id }) {
                guard previous.approval == item.approval else { throw PocketError.invalid }
                return
            }
            guard !value.approvals.contains(where: { $0.id == item.id }),
                  !value.reviews.contains(where: { $0.id == item.id }) else { throw PocketError.invalid }
            value.queued.append(item)
            value.recent = Array(([item] + value.recent).prefix(12))
            try persist(&value)
        }
    }

    func request(_ item: Capture) throws {
        guard role == .phone else { throw PocketError.invalid }
        try item.validate()
        var value = try state()
        guard value.reviews.count < 8, !value.reviews.contains(where: { $0.id == item.id }) else {
            throw PocketError.pending
        }
        guard !value.receipts.contains(item.id),
              !files.fileExists(atPath: receipts.appending(path: item.id.uuidString).path) else { throw PocketError.review }
        value.reviews.append(item)
        try persist(&value)
    }

    func decide(_ item: Capture, approve: Bool) throws {
        var value = try state()
        guard let match = value.reviews.first(where: { $0.approval == item.approval }) else { throw PocketError.review }
        if role == .watch {
            guard approve else { throw PocketError.invalid }
            if !value.approvals.contains(match.approval) { value.approvals.append(match.approval) }
        } else {
            if approve { try writeOnce(match) }
            value.reviews.removeAll { $0.id == item.id }
            value.remember(item.id)
        }
        try persist(&value)
    }

    /// A retry after a disconnect must not undo edits or resurrect a deleted note.
    private func writeOnce(_ item: Capture) throws {
        try ensure(receipts)
        let marker = receipts.appending(path: item.id.uuidString)
        if files.fileExists(atPath: marker.path) {
            let info = try marker.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink == false,
                  info.fileSize == 0 || info.fileSize == 32 else { throw PocketError.invalid }
            // Early previews wrote an empty marker. Never recreate a note
            // which may since have been edited or moved to Deleted.
            let stored = try Data(contentsOf: marker)
            guard stored.isEmpty || stored == item.approval.contentHash else { throw PocketError.invalid }
            return
        }
        let url = noteURL(item.id)
        guard !files.fileExists(atPath: bin.appending(path: url.lastPathComponent).path) else {
            throw PocketError.changed
        }
        if files.fileExists(atPath: url.path) {
            let note = try open(url)
            guard item.markdown.utf8.elementsEqual(note.text.utf8) else { throw PocketError.changed }
        } else {
            try create(item.markdown, id: item.id)
        }
        try item.approval.contentHash.write(to: marker, options: .atomic)
    }

    func packet() throws -> Data {
        let value = try state()
        return try Transfer(version: 1, role: role, instance: value.instance, revision: value.revision,
                            written: role == .watch ? Array(value.queued.prefix(8)) : [],
                            approvals: role == .watch ? Array(value.approvals.prefix(8)) : [],
                            reviews: role == .phone ? value.reviews : [],
                            receipts: role == .phone ? value.receipts : []).encoded()
    }

    @discardableResult
    func receive(_ bytes: Data) throws -> Bool {
        let frame = try Transfer.read(bytes, for: role)
        var value = try state()
        if role == .phone {
            guard !frame.written.isEmpty || !frame.approvals.isEmpty else { return true }
            // Validate the whole decision set first. A changed draft can never
            // get a receipt just because its UUID is the same.
            for token in frame.approvals {
                if let item = value.reviews.first(where: { $0.id == token.id }), item.approval != token {
                    throw PocketError.review
                }
            }
            for note in frame.written {
                guard !value.reviews.contains(where: { $0.id == note.id }) else { throw PocketError.invalid }
                if value.receipts.contains(note.id),
                   !files.fileExists(atPath: receipts.appending(path: note.id.uuidString).path) {
                    throw PocketError.review
                }
            }
            var changed = false
            for note in frame.written {
                try writeOnce(note)
                if !value.receipts.contains(note.id) { value.remember(note.id); changed = true }
            }
            for token in frame.approvals {
                if let item = value.reviews.first(where: { $0.approval == token }) {
                    try writeOnce(item)
                    value.reviews.removeAll { $0.id == token.id }
                    changed = true
                }
                if !value.receipts.contains(token.id) { value.remember(token.id); changed = true }
            }
            // With an old receipt set near the limit, a new ID may evict an
            // earlier one from this batch. Keep every ID in this reply.
            if changed {
                for id in frame.written.map(\.id) + frame.approvals.map(\.id) { value.remember(id) }
                try persist(&value)
            }
            return true
        }
        guard value.remote != frame.instance || value.remoteRevision < frame.revision else { return false }
        value.remote = frame.instance
        value.remoteRevision = frame.revision
        value.reviews = frame.reviews
        let ack = Set(frame.receipts)
        let prior = value.pendingCount
        value.queued.removeAll { ack.contains($0.id) }
        value.approvals.removeAll { ack.contains($0.id) || !frame.reviews.map(\.approval).contains($0) }
        try persist(&value)
        return prior > value.pendingCount && value.pendingCount > 0
    }
}
