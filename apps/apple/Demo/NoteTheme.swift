import Foundation

enum NoteTheme: String, CaseIterable, Codable, Sendable, Identifiable {
  case halo = "Halo", dusk = "Copper Dusk", fjord = "Northern Lights", koi = "Koi Pond"
  case manuscript = "Manuscript", blueprint = "Blueprint", field = "Field Journal", graphite = "Graphite"
  case sakura = "Sakura", marine = "Marine Log", espresso = "Espresso", nord = "Nord"
  case arcade = "Arcade", citrus = "Citrus", mulberry = "Mulberry", desert = "Desert Atlas"
  case alpine = "Alpine", letterpress = "Letterpress", terminal = "Terminal", lavender = "Lavender"
  case coral = "Coral Reef", slate = "Slate Studio", brass = "Brass Ledger", glacier = "Glacier"
  case observatory = "Observatory", herbarium = "Herbarium", drafting = "Drafting Room", zine = "Print Studio"
  case blueHour = "Blue Hour", stickerBook = "Sticker Book"

  var studio: StudyStudio? {
    switch self {
    case .blueHour: .blue
    case .stickerBook: .sticker
    default: nil
    }
  }
  var emblem: String? {
    switch self {
    case .blueHour: "🌃"; case .stickerBook: "🏷️"
    case .halo: "🪐"; case .dusk: "🌆"; case .fjord: "🌠"; case .koi: "🪷"
    case .observatory: "🌙"; case .herbarium: "🌿"; case .drafting: "📐"; case .zine: "🖋️"
    case .manuscript: "📜"; case .blueprint: "📏"; case .field: "🧭"; case .graphite: "✏️"
    case .sakura: "🌸"; case .marine: "⚓"; case .espresso: "☕"; case .nord: "🌌"
    case .arcade: "🕹️"; case .citrus: "🍋"; case .mulberry: "🫐"; case .desert: "🏜️"
    case .alpine: "🏔️"; case .letterpress: "📰"; case .terminal: "💻"; case .lavender: "🪻"
    case .coral: "🪸"; case .slate: "🪨"; case .brass: "🎺"; case .glacier: "🧊"
    }
  }
  var id: Self { self }

  enum Collection: String, CaseIterable, Sendable, Identifiable {
    case sky = "Sky", sea = "Ocean", plant = "Botanical", sun = "Sunlight"
    case print = "Print", tools = "Studio", play = "Play"
    var id: Self { self }
  }
  enum Face: String, Sendable { case sans = "System", serif = "Serif", mono = "Mono", round = "Round" }
  enum Paper: String, Sendable, CaseIterable {
    case plain = "Plain", ruled = "Ruled", dots = "Dots", grid = "Grid", crosses = "Crosses"
    case margin = "Margin", staff = "Staff", isometric = "Isometric", stars = "Stars"
  }
  enum Shape: Sendable { case soft, arch, facet, pebble, book, cut }
  struct Design: Sendable {
    let lightPaper, lightInk, lightAccent, lightDetail: UInt32
    let darkPaper, darkInk, darkAccent, darkDetail: UInt32
    let collection: Collection
    let shape: Shape
    let radius: CGFloat
    let face: Face
    let ruling: Paper
    let measure: VaultStyle.Measure
    let spacing: VaultStyle.Spacing
    init(_ lp: UInt32, _ li: UInt32, _ la: UInt32, _ ld: UInt32,
         _ dp: UInt32, _ di: UInt32, _ da: UInt32, _ dd: UInt32,
         _ collection: Collection, _ shape: Shape, _ radius: CGFloat,
         _ face: Face, _ ruling: Paper, _ measure: VaultStyle.Measure, _ spacing: VaultStyle.Spacing) {
      (lightPaper, lightInk, lightAccent, lightDetail) = (lp, li, la, ld)
      (darkPaper, darkInk, darkAccent, darkDetail) = (dp, di, da, dd)
      (self.collection, self.shape, self.radius) = (collection, shape, radius)
      (self.face, self.ruling, self.measure, self.spacing) = (face, ruling, measure, spacing)
    }
  }

  var searchText: String {
    [rawValue, design.collection.rawValue, design.ruling.rawValue, design.face.rawValue,
     design.spacing.rawValue, design.measure.rawValue].joined(separator: " ")
  }

  static func matching(_ query: String, in collection: Collection? = nil) -> [Self] {
    let words = query.split(whereSeparator: \.isWhitespace)
    return allCases.filter { preset in
      guard collection == nil || collection == preset.design.collection else { return false }
      return words.allSatisfy { preset.searchText.localizedCaseInsensitiveContains(String($0)) }
    }
  }

  static func cycle(from current: Self?, by step: Int) -> Self {
    let choices = allCases
    let start = current.flatMap { choices.firstIndex(of: $0) } ?? (step > 0 ? -1 : 0)
    return choices[(start + (step % choices.count) + choices.count) % choices.count]
  }

  // Preserve the original case names and raw values for existing vaults.
  var design: Design {
    switch self {
    case .blueHour:
      Design(0xEDEDF3, 0x171721, 0x313E90, 0x47475C, 0x171721, 0xEDEDF3, 0xC3C3CC, 0xE2E3ED,
             .sky, .soft, 12, .sans, .plain, .normal, .normal)
    case .stickerBook:
      Design(0xFFFFFF, 0x000000, 0x100F18, 0x5C4ADE, 0x171527, 0xFFFFFF, 0xE9CCFF, 0x55DB9C,
             .play, .soft, 22, .round, .dots, .generous, .relaxed)
    case .halo:
      Design(0xF8F8FF, 0x1B2040, 0x5244C4, 0x007275, 0x12142C, 0xF4F2FF, 0xB6A6FF, 0x5BE0D5,
             .sky, .soft, 27, .round, .plain, .normal, .relaxed)
    case .dusk:
      Design(0xFFF3E7, 0x402320, 0xA33F15, 0x763979, 0x2C1922, 0xFFE9DF, 0xFF9C64, 0xF6A5DF,
             .sun, .arch, 23, .serif, .plain, .normal, .relaxed)
    case .fjord:
      Design(0xEAF9F9, 0x102F36, 0x005F5F, 0x55479F, 0x09252F, 0xD9FFFA, 0x54EDD0, 0xBAA3FF,
             .sky, .facet, 18, .sans, .dots, .generous, .normal)
    case .koi:
      Design(0xFFF7EF, 0x42232B, 0xB12D31, 0x00635C, 0x18272A, 0xFFF1E4, 0xFF9485, 0x63E6CD,
             .sea, .pebble, 29, .round, .plain, .normal, .relaxed)
    case .manuscript:
      Design(0xFFF6DE, 0x302419, 0x814119, 0x364D87, 0x272019, 0xF4E5C7, 0xFFC478, 0x9AB9FF,
             .print, .book, 15, .serif, .margin, .compact, .relaxed)
    case .blueprint:
      Design(0xEAF4FF, 0x0A2A51, 0x07539F, 0x854108, 0x09264E, 0xDEF3FF, 0x5EE3FF, 0xFFB051,
             .tools, .cut, 12, .mono, .grid, .generous, .compact)
    case .field:
      Design(0xECF4DF, 0x21371A, 0x325F23, 0x914501, 0x1B291B, 0xE4F6D4, 0xA1DD6B, 0xFAC16B,
             .plant, .book, 17, .serif, .dots, .normal, .normal)
    case .graphite:
      Design(0xF3F3F1, 0x1A1D21, 0x343D4B, 0x96401F, 0x1A1D20, 0xEDF0F2, 0xCDD4D9, 0xFFAA73,
             .tools, .facet, 15, .sans, .plain, .normal, .compact)
    case .sakura:
      Design(0xFFF3F6, 0x522639, 0xA22A5A, 0x1B695E, 0x341A2B, 0xFFE9F0, 0xFF93BE, 0x64DFC9,
             .plant, .soft, 28, .round, .plain, .normal, .relaxed)
    case .marine:
      Design(0xEDF9F7, 0x113C47, 0x005972, 0x99412A, 0x0B293A, 0xE1FBFF, 0x6FDFFD, 0xFFA690,
             .sea, .book, 19, .mono, .ruled, .generous, .normal)
    case .espresso:
      Design(0xF9ECDC, 0x372116, 0x793E1C, 0x53512B, 0x261811, 0xFEE6CD, 0xF8AB76, 0xC4D987,
             .sun, .book, 21, .serif, .margin, .normal, .compact)
    case .nord:
      Design(0xF0F4FB, 0x233147, 0x3A5682, 0x00626D, 0x242D40, 0xE8F4FF, 0x98C5F7, 0x69E7E2,
             .sky, .facet, 20, .sans, .plain, .generous, .normal)
    case .arcade:
      Design(0xF6EFFF, 0x351455, 0x8026B6, 0x006260, 0x1E1033, 0xF8EAFF, 0xF399FF, 0x56F0CF,
             .play, .cut, 12, .mono, .crosses, .normal, .normal)
    case .citrus:
      Design(0xFFF8D9, 0x353312, 0x875100, 0x3A621B, 0x29250D, 0xFFF5C2, 0xFDD84D, 0xADF685,
             .sun, .soft, 30, .round, .dots, .compact, .relaxed)
    case .mulberry:
      Design(0xF9EEF4, 0x461933, 0x892358, 0x483989, 0x31132E, 0xFFE4F3, 0xFF8BC5, 0xC2A6FF,
             .print, .arch, 24, .serif, .plain, .compact, .normal)
    case .desert:
      Design(0xFBF0D5, 0x432B1B, 0x934510, 0x126065, 0x322016, 0xFCEACC, 0xF8B062, 0x60D5CE,
             .sun, .facet, 19, .sans, .crosses, .generous, .normal)
    case .alpine:
      Design(0xE9F6F1, 0x11322C, 0x0A6043, 0x254DA0, 0x0D2B25, 0xDCFFF6, 0x73E4AB, 0x92C1FF,
             .plant, .facet, 17, .sans, .plain, .compact, .relaxed)
    case .letterpress:
      Design(0xFFFAF1, 0x211D20, 0x9A2626, 0x244A70, 0x252122, 0xFFF5E3, 0xFF9585, 0x95C4F7,
             .print, .book, 11, .serif, .ruled, .generous, .relaxed)
    case .terminal:
      Design(0xECFAEC, 0x0D341D, 0x13612D, 0x36589E, 0x0D1C14, 0xD8F9DC, 0x68FF8D, 0x73CEFF,
             .play, .cut, 10, .mono, .plain, .generous, .compact)
    case .lavender:
      Design(0xF6F2FF, 0x302349, 0x67459F, 0x8A305B, 0x251D3A, 0xEFE9FF, 0xBEA7FF, 0xF3A5D5,
             .play, .pebble, 27, .round, .ruled, .normal, .relaxed)
    case .coral:
      Design(0xFFF0E6, 0x50231E, 0xA43422, 0x00665D, 0x331F25, 0xFFECE0, 0xFF9D7A, 0x71E9D7,
             .sea, .pebble, 26, .round, .plain, .generous, .normal)
    case .slate:
      Design(0xEEF3F6, 0x162C37, 0x325369, 0x654E8E, 0x192630, 0xE9F5FF, 0xA6DAED, 0xC6ACFF,
             .tools, .facet, 16, .sans, .dots, .normal, .compact)
    case .brass:
      Design(0xFAF2D7, 0x352D12, 0x71500B, 0x894332, 0x282215, 0xFFF1B9, 0xF4C259, 0xFFA58A,
             .play, .arch, 16, .mono, .staff, .normal, .normal)
    case .glacier:
      Design(0xEAF9FF, 0x14364C, 0x11527C, 0x3F4EAA, 0x0D2235, 0xE5F8FF, 0x90E9FF, 0xB2BEFF,
             .sea, .facet, 14, .sans, .isometric, .normal, .relaxed)
    case .observatory:
      Design(0xF8F4FF, 0x29233F, 0x6636AD, 0x915117, 0x181329, 0xF9EFFF, 0xC3A7FF, 0xF6C273,
             .sky, .arch, 22, .serif, .stars, .normal, .relaxed)
    case .herbarium:
      Design(0xF5F5DE, 0x22341B, 0x415E28, 0x903657, 0x212818, 0xF3F6D0, 0xBADD72, 0xF9A5C0,
             .plant, .book, 20, .serif, .margin, .compact, .relaxed)
    case .drafting:
      Design(0xEEF8F8, 0x123446, 0x0A5265, 0x914518, 0x102B31, 0xD9F5F3, 0x60DDDC, 0xF9B276,
             .tools, .cut, 13, .mono, .isometric, .generous, .compact)
    case .zine:
      Design(0xFFF0DA, 0x291A20, 0xAC2C1F, 0x3237A1, 0x281825, 0xFFF0D4, 0xFF8172, 0xA9ADFF,
             .print, .cut, 12, .round, .crosses, .generous, .relaxed)
    }
  }
}
