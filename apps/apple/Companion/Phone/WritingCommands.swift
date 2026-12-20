import Foundation

enum WritingCommand: String, Identifiable, CaseIterable {
    case whiteboard, task, heading, list, numbered, quote, date, divider, link
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .whiteboard: "pencil.and.scribble"
        case .link: "link"
        case .task: "checklist"
        case .heading: "textformat.size.larger"
        case .list: "list.bullet"
        case .numbered: "list.number"
        case .quote: "text.quote"
        case .date: "calendar"
        case .divider: "minus"
        }
    }
    var replacement: String? {
        switch self {
        case .whiteboard, .link: nil
        case .task: "- [ ] "
        case .heading: "## "
        case .list: "- "
        case .numbered: "1. "
        case .quote: "> "
        case .date: Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        case .divider: "---\n\n"
        }
    }
}

struct CommandLine: Equatable {
    let range: NSRange
    let source: String
    let matches: [WritingCommand]

    init?(in text: String, at selection: NSRange) {
        guard let row = WritingRules.endOfLine(in: text, at: selection),
              row.length > 0, row.length <= 24, (text as NSString).character(at: row.location) == 47 else { return nil }
        let source = (text as NSString).substring(with: row)
        let stem = source.dropFirst().lowercased()
        let matches = WritingCommand.allCases.filter { $0.rawValue.hasPrefix(stem) }
        guard !matches.isEmpty, NoteSyntax.isProse(text, at: row.location) else { return nil }
        self.range = row
        self.source = source
        self.matches = matches
    }

    var exact: WritingCommand? { WritingCommand(rawValue: source.dropFirst().lowercased()) }

    func stillPresent(in text: String) -> Bool {
        let end = NSRange(location: NSMaxRange(range), length: 0)
        return CommandLine(in: text, at: end) == self
    }
}

struct TextChange: Equatable {
    let range: NSRange
    let content: String
    var caret: NSRange { NSRange(location: range.location + content.utf16.count, length: 0) }
}

enum WritingRules {
    // Capture indentation and the original separator independently from
    // the task's state. A new item never inherits a completed checkbox.
    private static let list = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-*+]|([0-9]{1,9})([.)]))([ \t]+)(?:\[[xX ]\](?:[ \t]+|$))?(.*)$"#)

    static func endOfLine(in text: String, at selection: NSRange) -> NSRange? {
        let ns = text as NSString
        guard selection.length == 0, selection.location > 0, selection.location <= ns.length else { return nil }
        var start = 0, end = 0
        ns.getLineStart(&start, end: nil, contentsEnd: &end, for: selection)
        guard selection.location == end else { return nil }
        return NSRange(location: start, length: end - start)
    }

    static func nextListItem(in text: String, at selection: NSRange) -> TextChange? {
        let ns = text as NSString
        guard let row = endOfLine(in: text, at: selection), row.length > 1,
              let found = list.firstMatch(in: text, range: row), found.range == row,
              NoteSyntax.isProse(text, at: row.location) else { return nil }
        let tail = found.range(at: 6)
        let content = ns.substring(with: tail).trimmingCharacters(in: .whitespaces)
        // Return on an empty marker leaves the caret on a plain, empty line.
        if content.isEmpty { return TextChange(range: row, content: "") }
        if content.allSatisfy({ "-*+_ ".contains($0) }) { return nil }
        var marker = ns.substring(with: found.range(at: 2))
        if found.range(at: 3).location != NSNotFound {
            let digits = ns.substring(with: found.range(at: 3))
            guard let number = Int(digits), number < 999_999_999 else { return nil }
            let next = String(number + 1)
            marker = String(repeating: "0", count: max(0, digits.count - next.count)) +
                next + ns.substring(with: found.range(at: 4))
        }
        let check = tail.location > NSMaxRange(found.range(at: 5)) ? "[ ] " : ""
        let eol: String
        if NSMaxRange(row) < ns.length {
            eol = ns.character(at: NSMaxRange(row)) == 13 &&
                NSMaxRange(row) + 1 < ns.length && ns.character(at: NSMaxRange(row) + 1) == 10 ? "\r\n" : "\n"
        } else {
            eol = row.location >= 2 && ns.character(at: row.location - 2) == 13 &&
                ns.character(at: row.location - 1) == 10 ? "\r\n" : "\n"
        }
        let prefix = ns.substring(with: found.range(at: 1)) + marker + ns.substring(with: found.range(at: 5))
        return TextChange(range: selection, content: eol + prefix + check)
    }
}
