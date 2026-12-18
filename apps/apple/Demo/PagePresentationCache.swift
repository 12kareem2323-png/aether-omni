import Foundation

/// Only pure text results belong here. Do not retain URLs resolved against
/// the vault, actions, offsets, fonts, theme colours or SwiftUI views.
@MainActor final class PagePresentationCache {
  private final class Styles: NSObject {
    let value: AttributedString
    init(_ value: AttributedString) { self.value = value }
  }

  private let styles = NSCache<NSData, Styles>()
  private var markers = [Data: WritingLine]()

  init() {
    styles.countLimit = 256
    // This cost is source bytes, not an estimate of process RSS. AppKit
    // can also discard these entries when the system is under pressure.
    styles.totalCostLimit = 256 * 1024
  }

  func marker(for raw: String, code: Bool = false) -> WritingLine {
    guard !code, raw.utf8.count <= 1024, WritingLine.canHaveMarker(raw) else {
      return WritingLine(raw, code: code)
    }
    let key = Data(raw.utf8)
    if let existing = markers[key] { return existing }
    if markers.count >= 256 { markers.removeAll(keepingCapacity: true) }
    let result = WritingLine(raw)
    markers[key] = result
    return result
  }

  func inline(_ raw: String) -> AttributedString? {
    guard NoteFiles.mayContainMarkup(raw) else { return nil }
    // A decomposed accent and a composed one can compare equal as Strings.
    // Retain the exact UTF-8 spelling of the rendered text and link targets.
    let key = raw.utf8.count <= 8192 ? NSData(data: Data(raw.utf8)) : nil
    if let key, let hit = styles.object(forKey: key) { return hit.value }
    guard let value = try? AttributedString(
      markdown: WikiLink.preview(raw), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    else { return nil }
    if let key { styles.setObject(Styles(value), forKey: key, cost: key.length) }
    return value
  }
}
