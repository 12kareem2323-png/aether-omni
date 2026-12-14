import Foundation

@main enum WritingLineCheck {
  static func main() {
    let cases: [(String, WritingLine.Marker, String)] = [
      ("# Title", .heading(1), "Title"),
      ("## Torque", .heading(2), "Torque"),
      ("#tag", .text, "#tag"),
      ("- [ ] Sketch a lever", .task(false), "Sketch a lever"),
      ("  * [X]\tUse 4 N", .task(true), "Use 4 N"),
      ("- item", .bullet, "item"),
      ("  09) Sketch", .number("09)"), "Sketch"),
      ("> Quotation", .quote, "Quotation"),
      ("", .text, ""),
    ]
    for (source, marker, content) in cases {
      let line = WritingLine(source)
      precondition(line.marker == marker && line.content(of: source) == content)
      precondition((line.prefix + content).utf8.elementsEqual(source.utf8))
      let end = NSRange(location: content.utf16.count, length: 0)
      precondition(line.visibleRange(line.sourceRange(end), contentLength: content.utf16.count) == end)
    }
    let source = "  * [X]\tCafé 📝"
    let line = WritingLine(source)
    precondition(line.toggled(source) == "  * [ ]\tCafé 📝")
    let visible = line.content(of: source) as NSString
    let range = visible.range(of: "📝")
    let inFile = line.sourceRange(range)
    precondition((source as NSString).substring(with: inFile) == "📝")
    precondition(line.visibleRange(inFile, contentLength: visible.length) == range)
    precondition(line.visibleRange(NSRange(location: 0, length: 0), contentLength: visible.length).location == 0)
    precondition(WritingLine(source, code: true).content(of: source) == source)
    let page = "Café 📝\r\n\r\n- [ ] Learn\r\n"
    let rows = MarkdownBlock.parse(page)
    let joined = WritingLine.join(rows, at: 0, forward: true, in: page)
    precondition(joined?.text == "Café 📝Learn\r\n" && joined?.offset == "Café 📝".utf16.count)
    precondition(WritingLine.join(rows, at: 2, forward: false, in: page)?.text == joined?.text)
    let fenced = "Contents\n\n\u{60}\u{60}\u{60}\ncode\n\u{60}\u{60}\u{60}"
    precondition(WritingLine.join(MarkdownBlock.parse(fenced), at: 0, forward: true, in: fenced) == nil)
    print("PASS writing lines: heading and list markers, exact source restoration, checkbox case and indentation, code and Unicode caret mapping")
  }
}
