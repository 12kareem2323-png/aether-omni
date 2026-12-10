import SwiftUI

struct SketchCard {
  let label: String
  let symbol: String
  static let symbols = [
    "force":"arrow.right", "mass":"scalemass.fill", "motion":"figure.run", "beam":"level",
    "gear":"gearshape.2.fill", "battery":"battery.100", "bulb":"lightbulb.fill", "waves":"waveform",
    "water":"drop.fill", "heat":"flame.fill", "leaf":"leaf.fill", "sun":"sun.max.fill",
    "cell":"circle.hexagongrid.fill", "atom":"atom", "eye":"eye.fill", "brain":"brain.head.profile",
    "people":"person.2.fill", "document":"doc.text.fill", "book":"book.fill", "globe":"globe",
    "computer":"desktopcomputer", "chart":"chart.bar.fill", "clock":"clock.fill", "link":"link"
  ]
  static func read(_ plan: String) -> [Self] {
    var seen = Set<String>()
    return plan.split(whereSeparator: \.isNewline).compactMap { line in
      let parts = line.split(separator:"|", maxSplits:1)
      guard parts.count == 2, let symbol = symbols[String(parts[0])],
            seen.insert(parts[1].lowercased()).inserted else { return nil }
      return Self(label:String(parts[1].prefix(30)), symbol:symbol)
    }.prefix(3).map { $0 }
  }
}

struct ConceptSketch: View {
  let title: String
  let cards: [SketchCard]
  private let colors = [Color(red:0.18, green:0.33, blue:0.61), Color(red:0.12, green:0.42, blue:0.38), Color(red:0.61, green:0.31, blue:0.18)]
  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      Text(title).font(.system(size: 25, weight: .semibold, design: .serif))
      HStack(alignment: .top, spacing: 12) {
        ForEach(Array(cards.enumerated()), id:\.offset) { i, card in
          VStack(spacing: 14) {
            Image(systemName: card.symbol).font(.system(size: 44, weight: .medium))
              .symbolRenderingMode(.hierarchical).frame(height: 74)
            Text(card.label).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
          }.foregroundStyle(colors[i]).padding(13).frame(maxWidth: .infinity, minHeight: 145)
            .background(colors[i].opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        }
      }
    }.padding(26).frame(width:560).foregroundStyle(Color(white:0.12))
      .background(Color(red:0.98, green:0.97, blue:0.94)).environment(\.colorScheme,.light)
  }
}
