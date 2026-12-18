import Foundation

/// Fixed grammar for the synchronous parser. Swift Regex is not Sendable.
/// Each thread lazily compiles only the expressions it uses. No match, note
/// text, user-supplied pattern or actor state is retained between calls.
/// Always use .current at the point of a synchronous match, never across await.
final class NotePatterns {
  private init() {}

  static var current: NotePatterns {
    let storage = Thread.current.threadDictionary
    let key = "AetherOmni.NotePatterns"
    if let existing = storage[key] as? NotePatterns { return existing }
    let result = NotePatterns()
    storage[key] = result
    return result
  }

  private(set) lazy var hashtag = /(?:\x60+[^\x60]*\x60+|(?:^|\s)#([\p{L}\p{N}_][\p{L}\p{N}_\/-]*))/
  private(set) lazy var checklist = /^\s*[-+*]\s+\[([xX ])\]\s+(.+)$/
  private(set) lazy var wiki = /(?:`+[^`]*`+|(!?)\[\[([^\[\]\r\n]+)\]\])/
  private(set) lazy var anchor = /(?:^|\s)(\^[a-zA-Z0-9-]+)$/
  private(set) lazy var heading = /^#{1,6}\s+(.+)$/
  private(set) lazy var year = /\p{N}{4}/
  private(set) lazy var timestamp = /(?:^|[^\p{N}])\p{N}{1,2}[:.：]\p{N}{2}(?:[^\p{N}]|$)/
  private(set) lazy var taskPrefix = /^(?:[-*+]|\d+[.)])\s+\[[ xX]\]\s/
  private(set) lazy var dayFirst = /^\d{1,2}\s+\w+\s+\d{4}\s+at\s+/
  private(set) lazy var monthFirst = /^\w+\s+\d{1,2},\s+\d{4}\s+at\s+/
  private(set) lazy var backticks = /`+/
  private(set) lazy var titleMarker = /^([ \t]{0,3})(#{1,6})[ ]/
  private(set) lazy var checkMarker = /^[ \t]*[-*+][ \t]+\[([ xX])\][ \t]+/
  private(set) lazy var bulletMarker = /^[ \t]*([-*+])([ \t]+)/
  private(set) lazy var numberMarker = /^[ \t]*(\d{1,9}[.)])[ \t]+/
  private(set) lazy var quoteMarker = /^[ \t]{0,3}>[ \t]?/
  private(set) lazy var outline = /^#{1,6}\s+\S/
  private(set) lazy var title = /^(#{1,6}) (.*)$/
  private(set) lazy var emptyList = /^\s*(?:[-*+]\s+(?:\[[ xX]\])?|\d+[.)])\s*$/
  private(set) lazy var forceNewLine = /^\s*(?:#{1,6}\s|>|\|)/
  private(set) lazy var quantities = /[+-]?(?:[0-9]+(?:[.,][0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?(?:[ \t]*(?:°?[A-Za-zµΩω]+(?:\/[A-Za-zµΩω]+)?[²³]?|%))?/
  private(set) lazy var calculation = /(?i)(?:^|\s)([+-]?\d{1,12}(?:\.\d{1,8})?)\s*(plus|minus|times|multiplied by|divided by|[+*×÷\/−-])\s*([+-]?\d{1,12}(?:\.\d{1,8})?)\s*(=?)\s*$/
}
