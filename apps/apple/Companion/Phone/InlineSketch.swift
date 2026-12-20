import UIKit
import ImageIO

/// Only standalone local links in prose can become editable pictures.
enum SketchTokens {
    private static let matcher = try! NSRegularExpression(
        pattern: #"(?m)^(!\[Sketch\]\(_assets/sketch-[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}\.png\))(?=\r?$)"#
    )

    static func references(in source: String, limit: Int = .max) -> [(NSRange, SketchRef)] {
        guard source.contains("![Sketch](_assets/sketch-") else { return [] }
        let full = NSRange(location: 0, length: source.utf16.count)
        let raw = source as NSString
        var replacements: [(NSRange, SketchRef)] = []
        var scan = NoteSyntax.frontMatterEnd(source)
        var fence = NoteSyntax.Fence()
        matcher.enumerateMatches(in: source, range: full) { match, _, stop in
            guard let range = match?.range(at: 1), range.location >= scan else { return }
            while scan < range.location {
                let current = scan
                var end = 0
                raw.getLineStart(nil, end: &scan, contentsEnd: &end, for: .init(location: current, length: 0))
                _ = fence.isProse(raw, from: current, to: end)
            }
            if fence.isProse(raw, from: range.location, to: NSMaxRange(range)),
               let ref = SketchRef.last(in: raw.substring(with: range)) {
                replacements.append((range, ref))
                if replacements.count == limit { stop.pointee = true }
            }
        }
        return replacements
    }
}

/// A single projected character corresponds to one exact Markdown token.
/// Unknown images, partial links, code fences and arbitrary file paths stay text.
@MainActor
enum SketchProjection {
    static let token = NSAttributedString.Key("AetherSketchMarkdown")
    static func attachment(_ drawing: SketchRef, image: UIImage? = nil, width: CGFloat = 220) -> NSAttributedString {
        let icon = NSTextAttachment()
        if let image {
            icon.image = image
            let ratio = image.size.width / max(1, image.size.height)
            let w = min(width, max(44, 186 * ratio))
            icon.bounds = CGRect(x: 0, y: 0, width: w, height: min(186, w / ratio))
        } else {
            icon.image = UIImage(systemName: "pencil.and.scribble")
            icon.bounds = CGRect(x: 0, y: -4, width: 30, height: 24)
        }
        icon.accessibilityLabel = "Sketch"
        let character = NSMutableAttributedString(attachment: icon)
        character.addAttribute(token, value: drawing.markdown, range: NSRange(location: 0, length: 1))
        return character
    }

    static func decode(_ source: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: source)
        let replacements = SketchTokens.references(in: source, limit: 24)
        for (range, drawing) in replacements.reversed() {
            result.replaceCharacters(in: range, with: Self.attachment(drawing))
        }
        return result
    }

    static func entries(in source: NSAttributedString) -> [(NSRange, SketchRef)] {
        guard source.string.utf8.contains(0xef) else { return [] }
        var result: [(NSRange, SketchRef)] = []
        source.enumerateAttribute(token, in: NSRange(location: 0, length: source.length)) { value, range, _ in
            guard let string = value as? String, let ref = SketchRef.last(in: string),
                  ref.markdown.utf8.elementsEqual(string.utf8) else { return }
            // Adjacent copies may share an attribute run. Never replace ordinary characters.
            let raw = source.string as NSString
            for i in range.location..<NSMaxRange(range) where raw.character(at: i) == 0xFFFC {
                result.append((NSRange(location: i, length: 1), ref))
            }
        }
        return result
    }

    static func encode(_ source: NSAttributedString) -> String {
        let slots = entries(in: source)
        guard !slots.isEmpty else { return source.string }
        let plain = NSMutableString(string: source.string)
        for (range, ref) in slots.reversed() { plain.replaceCharacters(in: range, with: ref.markdown) }
        return plain as String
    }
}

@MainActor class SketchTextView: UITextView {
    private var loading: [SketchRef: Task<Void, Never>] = [:]
    private var thumbnails: [SketchRef: UIImage] = [:]
    private var previewWidth: CGFloat = 0
    var onMutation: ((SketchTextView) -> Void)?

    var markdown: String { SketchProjection.encode(textStorage) }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let width = max(64, min(430, floor(bounds.width - textContainerInset.left - textContainerInset.right - 18)))
        guard width != previewWidth else { return }
        previewWidth = width
        for (ref, image) in thumbnails { redraw(ref, image: image) }
    }

    func reloadImages(replacing edited: SketchRef? = nil) {
        let refs = Set(SketchProjection.entries(in: textStorage).map(\.1))
        thumbnails = thumbnails.filter { refs.contains($0.key) && $0.key != edited }
        for (ref, job) in loading where !refs.contains(ref) || ref == edited {
            job.cancel()
            loading.removeValue(forKey: ref)
        }
        for ref in refs {
            if let cached = thumbnails[ref] {
                redraw(ref, image: cached)
            } else if loading[ref] == nil {
                loading[ref] = Task { [weak self] in
                    let thumbnail = try? await ref.thumbnail()
                    guard !Task.isCancelled, let self else { return }
                    self.loading.removeValue(forKey: ref)
                    if let thumbnail {
                        let image = UIImage(cgImage: thumbnail)
                        self.thumbnails[ref] = image
                        self.redraw(ref, image: image)
                    }
                }
            }
        }
    }

    private func redraw(_ ref: SketchRef, image: UIImage) {
        let matches = SketchProjection.entries(in: textStorage).filter { $0.1 == ref }
        guard !matches.isEmpty else { return }
        let rendered = SketchProjection.attachment(ref, image: image, width: max(80, previewWidth))
        guard let icon = rendered.attribute(.attachment, at: 0, effectiveRange: nil) else { return }
        textStorage.beginEditing()
        for (range, _) in matches { textStorage.addAttribute(.attachment, value: icon, range: range) }
        textStorage.endEditing()
    }

    func addDrawing(_ drawing: SketchRef, replacing command: CommandLine? = nil) {
        // A cancelled or stale command must never erase unrelated writing.
        let slot = command.flatMap { $0.stillPresent(in: textStorage.string) ? $0.range : nil }
            ?? NSRange(location: min(NSMaxRange(selectedRange), textStorage.length), length: 0)
        let heading = slot.location == 0 || slot.length > 0 ? "" : "\n\n"
        let line = NSMutableAttributedString(string: heading)
        line.append(SketchProjection.attachment(drawing))
        line.append(NSAttributedString(string: "\n\n"))
        edit(slot, replacing: line, cursor: NSRange(location: slot.location + line.length, length: 0))
    }

    func change(_ change: TextChange, name: String) {
        edit(change.range, replacing: NSAttributedString(string: change.content), cursor: change.caret, name: name)
    }

    @discardableResult
    func toggle(_ item: TaskLine) -> Bool {
        let source = textStorage.string
        guard NoteSyntax.isProse(source, at: item.marker.location),
              NoteSyntax.task(in: source, row: item.row) == item,
              (source as NSString).lineRange(for: item.row).location == item.row.location else { return false }
        let current = source as NSString
        var rowEnd = 0
        current.getLineStart(nil, end: nil, contentsEnd: &rowEnd, for: item.row)
        guard rowEnd == NSMaxRange(item.row) else { return false }
        edit(item.marker, replacing: NSAttributedString(string: item.done ? " " : "x"),
             cursor: selectedRange, name: item.done ? "Reopen task" : "Complete task")
        return true
    }

    private func edit(_ range: NSRange, replacing replacement: NSAttributedString, cursor: NSRange,
                      name: String = "Sketch") {
        guard range.location >= 0, range.location <= textStorage.length,
              range.length <= textStorage.length - range.location else { return }
        let old = textStorage.attributedSubstring(from: range)
        let selection = selectedRange
        let next = NSRange(location: range.location, length: replacement.length)
        undoManager?.registerUndo(withTarget: self) { target in
            target.edit(next, replacing: old, cursor: selection, name: name)
        }
        undoManager?.setActionName(name)
        textStorage.replaceCharacters(in: range, with: replacement)
        let position = min(cursor.location, textStorage.length)
        selectedRange = NSRange(location: position, length: min(cursor.length, textStorage.length - position))
        onMutation?(self)
        if old.string.contains("\u{fffc}") || replacement.string.contains("\u{fffc}") { reloadImages() }
        scrollRangeToVisible(selectedRange)
    }

    override func copy(_ sender: Any?) {
        let selected = textStorage.attributedSubstring(from: selectedRange)
        guard !SketchProjection.entries(in: selected).isEmpty else { super.copy(sender); return }
        UIPasteboard.general.string = SketchProjection.encode(selected)
    }

    override func cut(_ sender: Any?) {
        let selected = textStorage.attributedSubstring(from: selectedRange)
        guard !SketchProjection.entries(in: selected).isEmpty else { super.cut(sender); return }
        copy(sender)
        if isEditable { insertText("") }
    }
}

extension SketchRef {
    nonisolated func thumbnail() async throws -> CGImage {
        let data = try await read()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 760,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw PocketError.unreadable }
        return image
    }
}
