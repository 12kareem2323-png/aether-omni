import Accelerate
import CryptoKit
import Foundation

/// A similarity score can suggest a page. Only Markdown creates a saved link.
struct LinkedPage: Identifiable, Sendable {
    enum Kind: Sendable { case both, incoming, outgoing, possible, other }
    let url: URL
    let title: String
    let excerpt: String
    let markdown: String?
    let kind: Kind
    let modified: Date
    var evidence: MatchEvidence?
    var id: URL { url }
    var alreadyLinked: Bool { kind == .outgoing || kind == .both }
    var canInsert: Bool { !alreadyLinked && markdown != nil }
}

/// A comparison always shows the two original passages. Similar text may
/// describe different measurements or reach the opposite conclusion.
struct MatchEvidence: Equatable, Sendable {
    let source: String
    let destination: String

    var caution: String? {
        func values(_ text: String) -> [String] {
            let normalized = text.replacingOccurrences(of: "−", with: "-")
            return normalized.matches(of: /[+-]?(?:[0-9]+(?:[.,][0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?(?:[ \t]*(?:°?[A-Za-zµΩω]+(?:\/[A-Za-zµΩω]+)?[²³]?|%))?/)
                .map { $0.output.filter { !$0.isWhitespace } }
        }
        func negative(_ text: String) -> Bool {
            let words = text.lowercased().replacingOccurrences(of: "’", with: "'")
                .split { !$0.isLetter && $0 != "'" }
            return words.contains { ["no", "not", "never", "without", "cannot"].contains($0) || $0.hasSuffix("n't") }
        }
        if values(source) != values(destination) { return "Check the values and units. These passages use different figures." }
        if negative(source) != negative(destination) { return "Check the wording. One passage may contradict the other." }
        return nil
    }
}

struct ConnectionList: Sendable {
    var links: [LinkedPage] = []
    var other: [LinkedPage] = []
    var missed = 0
    var ambiguous = 0
}

struct SimilarPages: Sendable {
    var pages: [LinkedPage] = []
    var checked = 0
    var available = 0
    var unavailable = false
}

struct TopicText: Sendable {
    let title: String
    let excerpt: String
    let references: Set<String>
    let phrases: [String]
    let limited: Bool

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping.lowercased()
    }

    static func linkTitle(_ title: String) -> String? {
        guard title != "Untitled", title != "Sketch", !title.isEmpty, title.count < 100,
              title.utf8.count <= 300, title != ".", title != "..",
              title.rangeOfCharacter(from: .init(charactersIn: "[]|#\\/").union(.controlCharacters)) == nil
        else { return nil }
        return "[[" + title + "]]"
    }

    private static let link = try! NSRegularExpression(pattern: #"\[\[([^\[\]\r\n]{1,512})\]\]"#)
    private static let skip = Set(["## key ideas", "## questions", "## next actions",
                                  "- [ ] review these notes", "## worked answer", "---"])
    private static let privateKey = try! NSRegularExpression(
        pattern: #"(?im)^[ \t]*(?:private[ \t]*:[ \t]*(?:true|yes)|(?:ai|aether_ai)[ \t]*:[ \t]*(?:off|false|no))[ \t]*(?:#[^\n]*)?\r?$"#)

    /// Ignore escaped brackets, code spans and comments.
    private static func readable(_ row: String, inComment: inout Bool) -> String {
        if !inComment && !row.contains("\u{60}") && !row.contains("<!--") && !row.contains("\\") { return row }
        var part = row[...], visible = "", ticks = 0
        while let c = part.first {
            if inComment {
                guard let end = part.range(of: "-->") else { break }
                part = part[end.upperBound...]
                inComment = false
                visible.append(" ")
            } else if c == "\u{60}" {
                let count = part.prefix { $0 == "\u{60}" }.count
                if ticks == 0 { ticks = count }
                else if ticks == count { ticks = 0; visible.append(" ") }
                part = part.dropFirst(count)
            } else if ticks == 0 && part.hasPrefix("<!--") {
                inComment = true
                part = part.dropFirst(4)
            } else if ticks == 0 && c == "\\" {
                part = part.dropFirst(2)
                visible.append(" ")
            } else {
                if ticks == 0 { visible.append(c) }
                part = part.dropFirst()
            }
        }
        return visible
    }

    init(_ text: String) {
        let ns = text as NSString
        var cursor = NoteSyntax.frontMatterEnd(text), fence = NoteSyntax.Fence()
        // Fail closed for incomplete front matter during a Files edit.
        let incomplete = cursor == 0 && (text.hasPrefix("---\n") || text.hasPrefix("---\r\n"))
        let noModel = incomplete || (cursor > 0 && Self.privateKey.firstMatch(in: text, range: .init(location: 0, length: cursor)) != nil)
        var name: String?, links: Set<String> = [], body: [String] = []
        var comment = false, overflow = false
        while cursor < ns.length {
            if Task.isCancelled { break }
            let start = cursor
            var end = 0
            ns.getLineStart(nil, end: &cursor, contentsEnd: &end, for: .init(location: start, length: 0))
            guard end > start, fence.isProse(ns, from: start, to: end) else { continue }
            // Don't let a single pasted data URI dominate the sheet.
            if end - start > 16_384 { overflow = true; continue }
            let raw = ns.substring(with: .init(location: start, length: end - start))
            let line = Self.readable(raw, inComment: &comment).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("![Sketch](") else { continue }
            if line.contains("[[") {
                let content = line as NSString
                Self.link.enumerateMatches(in: line, range: .init(location: 0, length: content.length)) { hit, _, stop in
                    guard let hit else { return }
                    if links.count >= 256 { overflow = true; stop.pointee = true; return }
                    let part = content.substring(with: hit.range(at: 1)).prefix { $0 != "|" && $0 != "#" }
                    let key = Self.key(String(part))
                    if !key.isEmpty, !key.contains("/"), !key.contains("\\") { links.insert(key) }
                }
            }
            if name == nil {
                let marker = ["### ", "## ", "# ", "- [ ] ", "- [x] ", "- [X] "].first(where: { line.hasPrefix($0) })
                name = String(line.dropFirst(marker?.count ?? 0).prefix(100))
                continue
            }
            guard body.count < 3, raw.trimmingCharacters(in: .whitespaces) == line,
                  !Self.skip.contains(line.lowercased()),
                  !line.hasPrefix("#"), !line.hasPrefix("!["),
                  !line.hasPrefix("[["), !line.contains("://"),
                  line.lazy.filter(\.isLetter).prefix(12).count >= 12 else { continue }
            body.append(String(line.prefix(380)))
        }
        let displayName = name?.trimmingCharacters(in: .whitespaces) ?? ""
        title = displayName.isEmpty ? "Untitled" : displayName
        excerpt = String((body.first ?? "").prefix(196))
        references = links
        limited = overflow
        if noModel || title == "Untitled" { phrases = [] }
        else if !body.isEmpty { phrases = body }
        else if title.split(whereSeparator: \.isWhitespace).count >= 4 && !title.contains("://") && !title.contains("[[") {
            phrases = [title]
        } else { phrases = [] }
    }
}

struct TopicCatalog: Sendable {
    let list: ConnectionList
    let current: TopicText
    let samples: [URL: [String]]

    /// Resolve against active note URLs only. A duplicate name, an external
    /// path and a missing target must never be resolved to a plausible page.
    init(source: URL, text: String, notes: [(PocketNote, TopicText)], missed: Int = 0) {
        let page = TopicText(text)
        current = page
        var lookup: [String: Set<URL>] = [:]
        func register(_ url: URL, _ title: String) {
            for name in [title, url.lastPathComponent, url.deletingPathExtension().lastPathComponent] {
                lookup[TopicText.key(name), default: []].insert(url)
            }
        }
        register(source, page.title)
        for (note, body) in notes where note.id != source { register(note.id, body.title) }
        func resolve(_ key: String) -> URL? {
            guard let matches = lookup[key], matches.count == 1 else { return nil }
            return matches.first
        }
        let outgoing = Set(page.references.compactMap(resolve))
        var result = ConnectionList(), passages: [URL: [String]] = [:]
        result.missed = missed + (page.limited ? 1 : 0)
        result.ambiguous = page.references.filter { (lookup[$0]?.count ?? 0) > 1 }.count
        var seen: Set<URL> = [source]
        for (note, body) in notes where seen.insert(note.id).inserted {
            if body.limited { result.missed += 1 }
            let incoming = body.references.contains { resolve($0) == source }
            let edge = outgoing.contains(note.url)
            let kind: LinkedPage.Kind = edge ? (incoming ? .both : .outgoing) : (incoming ? .incoming : .other)
            let unique = resolve(TopicText.key(body.title)) == note.url
            let item = LinkedPage(url: note.url, title: body.title, excerpt: body.excerpt,
                                  markdown: unique ? TopicText.linkTitle(body.title) : nil,
                                  kind: kind, modified: note.modified)
            if edge || incoming { result.links.append(item) }
            else {
                result.other.append(item)
                if !body.phrases.isEmpty { passages[note.url] = body.phrases }
            }
        }
        samples = passages
        list = result
    }

    static func read(source: URL, draft: String, notes: [PocketNote],
                     store: PocketStore = .live) async throws -> Self {
        var items: [(PocketNote, TopicText)] = [], missed = 0
        for note in notes where note.url != source {
            try Task.checkCancellation()
            do {
                let body = note.needsFullRead ? try await store.searchText(note.url, deleted: false) : note.text
                items.append((note, TopicText(body)))
            } catch is CancellationError { throw CancellationError() }
            catch { missed += 1 }
        }
        try Task.checkCancellation()
        return TopicCatalog(source: source, text: draft, notes: items, missed: missed)
    }
}

/// A notebook owns this actor. Never keep a model on the watch, serialize
/// a vector to disk, or run predictions on the editor's main thread.
actor LocalTopics {
    private var model: SentenceEncoder?
    private var cache: [SHA256.Digest: [Float]] = [:]
    private let resources: URL?
    private(set) var predictions = 0

    init(resources: URL? = Bundle.main.resourceURL?.appending(path: "TopicModel")) {
        self.resources = resources
    }

    func unload(clear: Bool = false) {
        model = nil
        if clear { cache.removeAll() }
    }

    private func vector(_ sentence: String) throws -> [Float] {
        try Task.checkCancellation()
        let key = SHA256.hash(data: Data(sentence.utf8))
        if let saved = cache[key] { return saved }
        if model == nil, let resources {
            model = try SentenceEncoder(resources: resources)
        }
        guard let model else { throw CocoaError(.fileReadNoSuchFile) }
        let vector = try model.vector(sentence)
        // At most 1.5 MiB of float payload, plus dictionary overhead.
        if cache.count >= 1024 { cache.removeAll(keepingCapacity: true) }
        cache[key] = vector
        predictions += 1
        return vector
    }

    func suggest(_ catalog: TopicCatalog, limit: Int = 48) throws -> SimilarPages {
        var result = SimilarPages()
        let source = catalog.current.phrases
        guard !source.isEmpty, !catalog.samples.isEmpty else { return result }
        result.available = catalog.samples.count
        var scored: [(Float, LinkedPage)] = []
        do {
            let queries = try source.map { try vector($0) }
            for item in catalog.list.other {
                try Task.checkCancellation()
                if result.checked >= limit { break }
                guard let texts = catalog.samples[item.id] else { continue }
                var peak: Float = -.infinity, excerpt = "", matched = ""
                for sentence in texts {
                    let target = try vector(sentence)
                    for (index, query) in queries.enumerated() {
                        let score = vDSP.dot(target, query)
                        if score > peak { peak = score; matched = source[index]; excerpt = sentence }
                    }
                }
                result.checked += 1
                // Suggest the source passage, never an inferred fact or an
                // automatic Markdown edit. Scores are not probabilities.
                if peak >= 0.52 {
                    scored.append((peak, LinkedPage(url: item.id, title: item.title, excerpt: excerpt,
                                                    markdown: item.markdown, kind: .possible,
                                                    modified: item.modified,
                                                    evidence: .init(source: matched, destination: excerpt))))
                }
            }
        } catch is CancellationError { throw CancellationError() }
        catch {
            result.unavailable = true
            return result
        }
        result.pages = scored.sorted {
            if $0.0 != $1.0 { return $0.0 > $1.0 }
            return $0.1.url.lastPathComponent < $1.1.url.lastPathComponent
        }.prefix(5).map(\.1)
        return result
    }
}
