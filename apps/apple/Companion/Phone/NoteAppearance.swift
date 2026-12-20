import UIKit

/// TextKit receives visual attributes only. Cursor positions, Markdown bytes
/// and the separate drawing attributes always refer to the same text.
@MainActor enum NoteAppearance {
    typealias Style = [NSAttributedString.Key: Any]

    static func paint(_ view: UITextView, changed: NSRange, entire: Bool, studio: StudyStudio = .blue) {
        let storage = view.textStorage
        let text = storage.string as NSString
        let start = min(storage.length, changed.location)
        let affected = NSRange(location: start, length: min(storage.length - start, changed.length))
        let target = entire ? NSRange(location: 0, length: storage.length) : text.paragraphRange(for: affected)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.paragraphSpacing = 5
        let ink = UIColor { traits in
            if traits.accessibilityContrast == .high { return .label }
            return traits.userInterfaceStyle == .dark ?
                UIColor(red: 237/255, green: 237/255, blue: 243/255, alpha: 1) : .black
        }
        func face(_ style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            let font: UIFont
            if studio == .sticker, let rounded = base.fontDescriptor.withDesign(.rounded) {
                font = UIFont(descriptor: rounded, size: size)
            } else { font = base }
            return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        }
        let body: Style = [.font: face(.body, size: 17, weight: .regular),
                           .foregroundColor: ink, .paragraphStyle: paragraph]
        let title = face(.title1, size: 28, weight: studio == .blue ? .medium : .heavy)
        let section = face(.title3, size: 21, weight: studio == .blue ? .medium : .bold)
        let subhead = face(.headline, size: 18, weight: .semibold)
        let small = UIFont.preferredFont(forTextStyle: .footnote)
        let quote = NSMutableParagraphStyle()
        quote.headIndent = 19
        quote.paragraphSpacing = 6
        quote.lineSpacing = 4

        storage.beginEditing()
        storage.addAttributes(body, range: target)
        storage.removeAttribute(.strikethroughStyle, range: target)
        var location = target.location
        let end = NSMaxRange(target)
        let large = text.length > 300_000
        // On very large imports, leave off-screen Markdown plain. Rendering
        // extra attributes for 100,000 lines can otherwise block the keyboard.
        let upper = large && entire ? min(end, 12_000) : end
        let metadata = NoteSyntax.frontMatterEnd(storage.string)
        var fence = NoteSyntax.Fence()
        while location < upper {
            let here = location
            var contentEnd = 0
            text.getLineStart(nil, end: &location, contentsEnd: &contentEnd,
                              for: NSRange(location: here, length: 0))
            guard contentEnd > here else { continue }
            let line = NSRange(location: here, length: contentEnd - here)
            if here < metadata {
                storage.addAttributes([.foregroundColor: UIColor.secondaryLabel, .font: small], range: line)
                continue
            }
            let first = text.character(at: here)
            if entire && !fence.isProse(text, from: here, to: contentEnd) {
                storage.addAttribute(.font, value: UIFont.monospacedSystemFont(
                    ofSize: small.pointSize, weight: .regular), range: line)
                continue
            }
            guard here == 0 || first == 35 || first == 62 || first == 45 || first == 42 ||
                  first == 43 || first == 32 || first == 9 || (48...57).contains(first) else { continue }
            let head = text.substring(with: NSRange(location: here, length: min(10, line.length)))
            // When updating one paragraph avoid interpreting a code example
            // as a heading or task. Plain paragraphs never need a fence scan.
            if !entire, !large, !NoteSyntax.isProse(storage.string, at: here) { continue }
            if let prefix = ["# ", "## ", "### "].first(where: { head.hasPrefix($0) }) {
                let length = prefix.utf16.count
                let font = length == 2 ? title : length == 3 ? section : subhead
                storage.addAttribute(.font, value: font, range: line)
                storage.addAttributes([.font: small, .foregroundColor: UIColor.secondaryLabel],
                                      range: NSRange(location: here, length: length))
            } else if head.hasPrefix("> ") {
                storage.addAttributes([.foregroundColor: UIColor.secondaryLabel, .paragraphStyle: quote,
                                       .font: UIFont.italicSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize)],
                                      range: line)
                storage.addAttribute(.foregroundColor, value: UIColor.systemIndigo, range: NSRange(location: here, length: 1))
            } else if head.hasPrefix("- ") || head.hasPrefix("* ") || head.hasPrefix("+ ") ||
                        first == 32 || first == 9 || (48...57).contains(first) {
                guard let item = NoteSyntax.task(in: storage.string, row: line) else { continue }
                let endMarker = NSMaxRange(item.marker) + 1
                let badge = NSRange(location: here, length: endMarker - here)
                storage.addAttributes([.foregroundColor: item.done ? UIColor.systemTeal : UIColor.systemIndigo,
                                       .font: UIFont.monospacedSystemFont(ofSize: small.pointSize, weight: .semibold)],
                                      range: badge)
                if item.done, contentEnd > endMarker {
                    let tail = NSRange(location: endMarker, length: contentEnd - endMarker)
                    storage.addAttributes([.foregroundColor: UIColor.secondaryLabel,
                                           .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: tail)
                }
            } else if here == 0 && first != 0xFFFC {
                storage.addAttribute(.font, value: title, range: line)
            }
        }
        storage.endEditing()
        var typing = body
        if view.selectedRange.location == 0 && storage.length == 0 { typing[.font] = title }
        view.typingAttributes = typing
    }
}
