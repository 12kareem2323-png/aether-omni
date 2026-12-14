import Foundation

enum NoteTheme: String, CaseIterable, Codable, Sendable, Identifiable {
  case halo = "Halo", dusk = "Copper Dusk", fjord = "Northern Lights", koi = "Koi Pond"
  case manuscript = "Manuscript", blueprint = "Blueprint", field = "Field Journal", graphite = "Graphite"
  case sakura = "Sakura", marine = "Marine Log", espresso = "Espresso", nord = "Nord"
  case arcade = "Arcade", citrus = "Citrus", mulberry = "Mulberry", desert = "Desert Atlas"
  case alpine = "Alpine", letterpress = "Letterpress", terminal = "Terminal", lavender = "Lavender"
  case coral = "Coral Reef", slate = "Slate Studio", brass = "Brass Ledger", glacier = "Glacier"
  case observatory = "Observatory", herbarium = "Herbarium", drafting = "Drafting Room", zine = "Print Studio"
  var emblem: String? {
    switch self {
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

  enum Face { case sans, serif, mono, round }
  enum Paper { case plain, ruled, dots, grid }
  struct Design {
    let lightPaper, lightInk, lightAccent, darkPaper, darkInk, darkAccent: UInt32
    let face: Face
    let ruling: Paper
    let measure: VaultStyle.Measure
    let spacing: VaultStyle.Spacing
    init(_ lp: UInt32, _ li: UInt32, _ la: UInt32, _ dp: UInt32, _ di: UInt32, _ da: UInt32,
         _ face: Face, _ ruling: Paper, _ measure: VaultStyle.Measure, _ spacing: VaultStyle.Spacing) {
      (lightPaper, lightInk, lightAccent) = (lp, li, la)
      (darkPaper, darkInk, darkAccent) = (dp, di, da)
      (self.face, self.ruling, self.measure, self.spacing) = (face, ruling, measure, spacing)
    }
  }
  var design: Design {
    switch self {
    case .halo: Design(0xF4F4FF, 0x212338, 0x5346BA, 0x191930, 0xF0F0FF, 0xBEB7FF, .round, .plain, .normal, .relaxed)
    case .dusk: Design(0xFCF1E7, 0x41271E, 0x963816, 0x2A1D24, 0xFDEAE1, 0xFFA576, .serif, .plain, .normal, .relaxed)
    case .fjord: Design(0xEFFAF8, 0x173839, 0x036259, 0x0C232B, 0xDAF5F3, 0x72E2D6, .sans, .dots, .generous, .normal)
    case .koi: Design(0xFFF5F2, 0x3E242F, 0xA33646, 0x2C1925, 0xFFE8EC, 0xFF9EA4, .round, .plain, .normal, .relaxed)
    case .observatory: Design(0xF6F1FF, 0x332B48, 0x684497, 0x201C30, 0xF2E8FF, 0xD2B5FF, .serif, .dots, .normal, .relaxed)
    case .herbarium:   Design(0xF1F4DE, 0x263220, 0x456039, 0x1D2B22, 0xE6EEDB, 0xAED996, .serif, .ruled, .compact, .relaxed)
    case .drafting:    Design(0xE7F5FC, 0x1C354C, 0x16597F, 0x152631, 0xDCECF5, 0x75D7F6, .mono, .grid, .generous, .compact)
    case .zine:        Design(0xFFEFDB, 0x35221F, 0xA03C33, 0x312126, 0xFFF1DC, 0xFFA092, .round, .plain, .generous, .relaxed)
    case .manuscript:  Design(0xFAF5E9, 0x39291C, 0x864020, 0x2A231D, 0xF2E5CD, 0xEBAE79, .serif, .plain, .compact, .relaxed)
    case .blueprint:   Design(0xEDF5FF, 0x163354, 0x155A99, 0x102945, 0xE0F1FF, 0x83D2FF, .mono, .grid, .generous, .compact)
    case .field:       Design(0xF1F3E6, 0x2A3623, 0x45682F, 0x1B2B21, 0xE0EBD5, 0xB1D994, .serif, .dots, .normal, .normal)
    case .graphite:    Design(0xF0F0EE, 0x272829, 0x51565C, 0x222326, 0xEEEEEA, 0xC1C6CE, .sans, .plain, .normal, .compact)
    case .sakura:      Design(0xFFF1F5, 0x482B37, 0x9B3D63, 0x33232D, 0xF5E3EA, 0xF0A1BC, .round, .plain, .normal, .relaxed)
    case .marine:      Design(0xEDF7F6, 0x143C3E, 0x00626B, 0x102D36, 0xD7EFF0, 0x77D4D9, .mono, .ruled, .generous, .normal)
    case .espresso:    Design(0xF1E8DF, 0x382A25, 0x794934, 0x281D19, 0xF5E1D0, 0xEDA979, .serif, .plain, .normal, .compact)
    case .nord:        Design(0xEFF2F6, 0x293748, 0x435F88, 0x29313E, 0xE6EDF5, 0x9CC2E8, .sans, .plain, .generous, .normal)
    case .arcade:      Design(0xF4EFFF, 0x332347, 0x80359E, 0x231631, 0xF1E7FA, 0xEBA0FF, .mono, .dots, .normal, .normal)
    case .citrus:      Design(0xFFF7DE, 0x3E341F, 0x855915, 0x302C19, 0xF6EDCD, 0xE9C74F, .round, .dots, .compact, .relaxed)
    case .mulberry:    Design(0xF8ECF3, 0x41243A, 0x853563, 0x301F31, 0xF1E0EC, 0xE5A0CF, .serif, .plain, .compact, .normal)
    case .desert:      Design(0xFAEFDB, 0x44331F, 0x945126, 0x31271C, 0xF5E6CB, 0xECB775, .sans, .grid, .generous, .normal)
    case .alpine:      Design(0xEDF4EF, 0x1C3A30, 0x27664F, 0x172923, 0xDDECE4, 0x8DD8B4, .sans, .plain, .compact, .relaxed)
    case .letterpress: Design(0xFCF9F0, 0x282525, 0x93352E, 0x272324, 0xF2EDE3, 0xE79B88, .serif, .ruled, .generous, .relaxed)
    case .terminal:    Design(0xEDF5EC, 0x213B24, 0x296136, 0x121E17, 0xD2EBD5, 0x7BE096, .mono, .plain, .generous, .compact)
    case .lavender:    Design(0xF4F0FC, 0x332D48, 0x655397, 0x282437, 0xEBE4F8, 0xC8B7EF, .round, .ruled, .normal, .relaxed)
    case .coral:       Design(0xFFF1E9, 0x4A2D27, 0xA04430, 0x332320, 0xFFE4D9, 0xFFAF92, .round, .plain, .generous, .normal)
    case .slate:       Design(0xE9EFF2, 0x23343B, 0x396271, 0x202A30, 0xE1EBEF, 0x96C4CC, .sans, .dots, .normal, .compact)
    case .brass:       Design(0xF6F0D8, 0x3D3521, 0x755514, 0x2B291F, 0xF2E7CA, 0xDBBC71, .mono, .ruled, .normal, .compact)
    case .glacier:     Design(0xECF9FB, 0x193741, 0x17677B, 0x192D38, 0xDDF3FA, 0x8AD9ED, .sans, .grid, .normal, .relaxed)
    }
  }
}
