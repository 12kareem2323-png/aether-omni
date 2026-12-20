import Foundation

/// Offsets refer to the string we inspected. For edits that is the TextKit
/// projection, where a drawing occupies one character, not a Markdown path.
struct TaskLine: Identifiable, Equatable, Sendable {
    let id: Int
    let label: String
    let done: Bool
    let marker: NSRange
    let row: NSRange
}

struct TaskDigest: Equatable, Sendable {
    var total = 0
    var completed = 0
    var next: String?
    var finished: Bool { total > 0 && completed == total }

    init() {}
    init(_ source: String) {
        guard source.contains("[") else { return }
        var progress = TaskDigest()
        NoteSyntax.tasks(in: source) { item in
            progress.total += 1
            if item.done { progress.completed += 1 }
            else if progress.next == nil { progress.next = String(item.label.prefix(140)) }
        }
        self = progress
    }
}

enum NoteSyntax {
    // Exclude examples in code fences and front matter. The generated range
    // points only to the space or x inside the checkbox.
    private static let check = try! NSRegularExpression(
        pattern: #"^[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+\[([ xX])\](?:[ \t]+(.*)|$)"#)
    private static let metadata = try! NSRegularExpression(
        pattern: #"(?m)^(?:---|\.\.\.)[ \t]*\r?$"#)

    static func taskLines(in text: String, limit: Int = 500, matching query: String = "") -> [TaskLine] {
        var items: [TaskLine] = []
        tasks(in: text, limit: limit, matching: query) { items.append($0) }
        return items
    }

    /// Share the same view of front matter and code examples between the
    /// task list, the Return key, the command palette and inline drawings.
    static func frontMatterEnd(_ text: String) -> Int {
        guard text.hasPrefix("---\n") || text.hasPrefix("---\r\n") else { return 0 }
        let ns = text as NSString
        let from = ns.lineRange(for: .init(location: 0, length: 0)).length
        guard let closing = metadata.firstMatch(in: text, range: .init(location: from, length: ns.length - from))
        else { return 0 }
        return NSMaxRange(ns.lineRange(for: closing.range))
    }

    struct Fence {
        private var open: (unichar, Int)?

        mutating func isProse(_ ns: NSString, from start: Int, to end: Int) -> Bool {
            var content = start
            while content < end && (ns.character(at: content) == 32 || ns.character(at: content) == 9) {
                content += 1
            }
            guard content < end else { return open == nil }
            let first = ns.character(at: content)
            guard first == 96 || first == 126 else { return open == nil }
            var pos = content
            while pos < end && ns.character(at: pos) == first { pos += 1 }
            let n = pos - content
            guard n >= 3 else { return open == nil }
            if let current = open {
                if current.0 == first, n >= current.1,
                   ns.substring(with: NSRange(location: pos, length: end - pos)).allSatisfy(\.isWhitespace) {
                    open = nil
                }
            } else { open = (first, n) }
            return false
        }
    }

    /// Called only for an actual command or a candidate list continuation.
    /// Offsets are always measured in the current editor's UTF-16 string.
    static func isProse(_ text: String, at position: Int) -> Bool {
        let ns = text as NSString
        var start = frontMatterEnd(text), fence = Fence()
        guard position >= start, position <= ns.length else { return false }
        while start < ns.length {
            var next = 0, end = 0
            ns.getLineStart(nil, end: &next, contentsEnd: &end, for: .init(location: start, length: 0))
            let prose = fence.isProse(ns, from: start, to: end)
            if next > position || end == position { return prose }
            start = next
        }
        return fence.isProse(ns, from: start, to: start)
    }

    static func tasks(in text: String, limit: Int = .max, matching query: String = "", each: (TaskLine) -> Void) {
        guard limit > 0, text.utf8.contains(91) else { return }
        let ns = text as NSString
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var cursor = frontMatterEnd(text), count = 0
        var fence = Fence()
        while cursor < ns.length && count < limit {
            if Task.isCancelled { return }
            let begin = cursor
            var end = 0
            ns.getLineStart(nil, end: &cursor, contentsEnd: &end, for: .init(location: begin, length: 0))
            guard fence.isProse(ns, from: begin, to: end) else { continue }
            let row = NSRange(location: begin, length: end - begin)
            guard let task = task(in: text, row: row),
                  needle.isEmpty || match(needle, in: task.label) != nil else { continue }
            count += 1
            each(task)
        }
    }

    static func task(in text: String, row: NSRange) -> TaskLine? {
        let ns = text as NSString
        guard row.location >= 0, row.length > 0, row.location <= ns.length,
              row.length <= ns.length - row.location,
              let hit = check.firstMatch(in: text, range: row) else { return nil }
        let marker = hit.range(at: 1)
        let label = hit.range(at: 2)
        let name = label.location == NSNotFound ? "" :
            ns.substring(with: label).trimmingCharacters(in: .whitespaces)
        return TaskLine(id: marker.location, label: name.isEmpty ? "Untitled task" : name,
                        done: ns.character(at: marker.location) != 32, marker: marker, row: row)
    }

    static func match(_ query: String, in text: String) -> NSRange? {
        guard !query.isEmpty else { return nil }
        let ns = text as NSString
        return match(query, in: ns, range: NSRange(location: 0, length: ns.length))
    }

    /// Some Foundation searches return only the base letter, leaving a
    /// decomposed accent (or part of an emoji) outside the match.
    static func match(_ query: String, in text: NSString, range: NSRange, backwards: Bool = false) -> NSRange? {
        var flags: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        if backwards { flags.insert(.backwards) }
        let hit = text.range(of: query, options: flags, range: range, locale: .current)
        guard hit.location != NSNotFound, hit.length > 0 else { return nil }
        let full = text.rangeOfComposedCharacterSequences(for: hit)
        guard full.location >= range.location, NSMaxRange(full) <= NSMaxRange(range) else { return nil }
        return full
    }

    static func snippet(_ range: NSRange, in text: String) -> String {
        let ns = text as NSString
        let start = max(0, range.location - 42)
        let end = min(ns.length, NSMaxRange(range) + 95)
        let part = ns.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        let sample = ns.substring(with: part).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start > 0 ? "…" : "") + sample + (end < ns.length ? "…" : "")
    }
}

struct PageMatch: Equatable, Sendable {
    let query: String
    let excerpt: String
    let inTitle: Bool
}

enum ContentScope: String, CaseIterable, Identifiable, Sendable {
    case everything = "All notes", drawings = "Drawings", links = "Linked", open = "Open tasks"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .everything: "doc.on.doc"
        case .drawings: "pencil.and.outline"
        case .links: "link"
        case .open: "checklist"
        }
    }
}

struct NotebookResults: Sendable {
    var rows: [PocketNote] = []
    var tasks: [URL: TaskDigest] = [:]
    var matches: [URL: PageMatch] = [:]
    var skipped = 0
}

/// No persistent search index or second copy of the user's vault. Cache small
/// summaries and a bounded amount of long text. Only scan outside the main
/// actor. A new query cancels the previous pass between files.
actor PageIndex {
    private struct Record {
        let preview: PocketNote
        let tasks: TaskDigest
        let linked: Bool
        let illustrated: Bool
        var text: String?
    }
    private var cache: [URL: Record] = [:]
    private var retainedBytes = 0
    private let budget: Int
    private let store: PocketStore

    init(store: PocketStore = .live, budget: Int = 6 * 1024 * 1024) {
        self.store = store
        self.budget = max(0, budget)
    }
    func reset() {
        cache = [:]
        retainedBytes = 0
    }
    private func remove(_ key: URL) {
        if let old = cache.removeValue(forKey: key), let text = old.text { retainedBytes -= text.utf8.count }
    }
    func search(_ notes: [PocketNote], deleted: Bool, onlyTasks: Bool, query raw: String,
                scope: ContentScope = .everything) async throws -> NotebookResults {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let active = Set(notes.map(\.url))
        for key in cache.keys where !active.contains(key) { remove(key) }
        var result = NotebookResults(), bodyMatches: [PocketNote] = []
        for note in notes {
            try Task.checkCancellation()
            let url = note.url
            if let cached = cache[url], cached.preview != note { remove(url) }
            var full = cache[url]?.text ?? note.text
            if note.needsFullRead && cache[url]?.text == nil && (cache[url] == nil || !q.isEmpty) {
                do {
                    full = try await store.searchText(url, deleted: deleted)
                    try Task.checkCancellation()
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    result.skipped += 1
                    // A file that is still downloading or too large should
                    // remain visible and openable from its preview.
                }
            }
            let tasks = cache[url]?.tasks ?? TaskDigest(full)
            // Keep only flags beyond the text budget. Check the same syntax as the
            // editor so fenced examples don't become phantom drawings or links.
            let linked = cache[url]?.linked ?? (full.contains("[[") && !TopicText(full).references.isEmpty)
            let illustrated = cache[url]?.illustrated ?? (full.contains("![Sketch](")
                && !SketchTokens.references(in: full, limit: 1).isEmpty)
            // The digest stops early when the user changes their search.
            // Only complete results may survive the next keystroke.
            try Task.checkCancellation()
            if cache[url] == nil && (!note.needsFullRead || full.utf8.count == note.byteCount) {
                let bytes = full.utf8.count
                let keep = note.needsFullRead && bytes <= budget - retainedBytes
                if keep { retainedBytes += bytes }
                cache[url] = Record(preview: note, tasks: tasks, linked: linked,
                                    illustrated: illustrated, text: keep ? full : nil)
            }
            if tasks.total > 0 { result.tasks[url] = tasks }
            if onlyTasks && tasks.total == 0 { continue }
            switch scope {
            case .links where !linked, .drawings where !illustrated, .open where tasks.total == tasks.completed:
                continue
            default: break
            }
            if q.isEmpty { result.rows.append(note); continue }
            guard let match = NoteSyntax.match(q, in: full) else { continue }
            let title = NoteSyntax.match(q, in: note.title) != nil
            result.matches[url] = PageMatch(query: q, excerpt: NoteSyntax.snippet(match, in: full), inTitle: title)
            if title { result.rows.append(note) } else { bodyMatches.append(note) }
        }
        result.rows += bodyMatches
        return result
    }
}

/// Most searches have few matches. For very frequent text keep a bounded
/// result and find the next occurrence on demand. No array per character.
struct ReadingMatch: Equatable, Sendable {
    let query: String
    let range: NSRange
    private let known: [NSRange]?
    private let index: Int

    var multiple: Bool { known?.count != 1 }
    var counter: String? { known.map { "\(index + 1) of \($0.count)" } }

    static func first(_ query: String, in text: String) -> Self? {
        guard !query.isEmpty else { return nil }
        let raw = text as NSString
        var cursor = 0, list = [NSRange]()
        while cursor < raw.length {
            if Task.isCancelled { return nil }
            let rest = NSRange(location: cursor, length: raw.length - cursor)
            guard let hit = NoteSyntax.match(query, in: raw, range: rest) else { break }
            if list.count >= 256 {
                return Self(query: query, range: list[0], known: nil, index: 0)
            }
            list.append(hit)
            cursor = NSMaxRange(hit)
        }
        guard let start = list.first else { return nil }
        return Self(query: query, range: start, known: list, index: 0)
    }

    func moving(backwards: Bool, in text: String) -> Self? {
        let raw = text as NSString
        guard range.location >= 0, NSMaxRange(range) <= raw.length else { return nil }
        if let known {
            let destination = (index + (backwards ? -1 : 1) + known.count) % known.count
            let hit = known[destination]
            guard NSMaxRange(hit) <= raw.length,
                  NoteSyntax.match(query, in: raw, range: hit) == hit else { return nil }
            return Self(query: query, range: hit, known: known, index: destination)
        }
        let before = NSRange(location: 0, length: range.location)
        let after = NSRange(location: NSMaxRange(range), length: raw.length - NSMaxRange(range))
        for part in (backwards ? [before, after] : [after, before]) where part.length > 0 {
            guard !Task.isCancelled else { return nil }
            if let hit = NoteSyntax.match(query, in: raw, range: part, backwards: backwards) {
                return Self(query: query, range: hit, known: nil, index: 0)
            }
        }
        return nil
    }
}
