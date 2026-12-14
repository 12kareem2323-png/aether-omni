import AppKit

/// Dictionary policy for individual words. Machine-specific results are optional.
/// A suggestion is a suffix the writer can accept with Tab. An automatic change
/// is a separate, more conservative decision made at the word boundary.
@MainActor
struct NotebookDictionary {
  let language: String
  let learned: (String) -> Bool
  let misspelled: (String, String) -> Bool
  let replacement: (String, String) -> String?
  let completions: (String, String) -> [String]

  static var mac: Self {
    let checker = NSSpellChecker.shared
    func range(_ word: String) -> NSRange { NSRange(location: 0, length: word.utf16.count) }
    return Self(
      language: checker.language(),
      learned: { checker.hasLearnedWord($0) },
      misspelled: { word, code in
        checker.checkSpelling(of: word, startingAt: 0, language: code, wrap: false,
                              inSpellDocumentWithTag: 0, wordCount: nil) == range(word)
      },
      replacement: { word, code in
        checker.correction(forWordRange: range(word), in: word, language: code, inSpellDocumentWithTag: 0)
      },
      completions: { word, code in
        checker.completions(forPartialWordRange: range(word), in: word, language: code,
                             inSpellDocumentWithTag: 0) ?? []
      })
  }

  private var english: Bool { language == "en" || language.hasPrefix("en_") || language.hasPrefix("en-") }
  private var codes: [String] {
    guard english else { return [language] }
    return ["en_GB", "en_US"]
  }

  /// These stems can be accepted abbreviations on one Mac but unfinished
  /// words on another. Only offer them as previews. A real word such as
  /// “moment”, “inform” or “experiment” must never expand automatically.
  private static let studyStems = [
    "accel": "acceleration", "ampli": "amplitude", "angul": "angular",
    "assig": "assignment", "atmos": "atmosphere", "calcu": "calculation",
    "capac": "capacity", "carbo": "carbon", "centrip": "centripetal",
    "chemi": "chemical", "chromos": "chromosome", "coeff": "coefficient",
    "conclu": "conclusion", "condit": "condition", "conserva": "conservation",
    "conversi": "conversion", "defini": "definition", "deflec": "deflection",
    "densi": "density", "deriva": "derivative", "diagr": "diagram",
    "dimen": "dimension", "directi": "direction", "displa": "displacement",
    "effic": "efficiency", "electri": "electricity", "energ": "energy",
    "engin": "engineering", "equat": "equation", "equili": "equilibrium",
    "evalu": "evaluation", "examp": "example", "experim": "experiment",
    "explan": "explanation", "frequ": "frequency", "frict": "friction",
    "gravi": "gravity", "gravitati": "gravitational", "hypoth": "hypothesis",
    "inerti": "inertia", "infor": "information", "instruc": "instructions",
    "interpr": "interpretation", "kinet": "kinetic", "magni": "magnitude",
    "materi": "material", "measu": "measurement", "mecha": "mechanical",
    "methodol": "methodology", "microsco": "microscope", "molec": "molecule",
    "momen": "momentum", "motio": "motion", "observ": "observation",
    "organisat": "organisation", "organiza": "organization", "perpend": "perpendicular",
    "photosy": "photosynthesis", "poten": "potential", "pressu": "pressure",
    "proba": "probability", "propor": "proportional", "questi": "question",
    "resea": "research", "resista": "resistance", "revis": "revision",
    "secon": "second", "solut": "solution", "specificat": "specification",
    "summar": "summary", "tempe": "temperature", "theor": "theory",
    "transf": "transfer", "varia": "variable", "veloc": "velocity",
    "vibra": "vibration", "voltag": "voltage", "wavel": "wavelength"
  ]

  // Independent of the user's preferred spelling of British or American words.
  private static let commonTypos = [
    "becuase": "because", "beacuse": "because", "caluclation": "calculation",
    "definately": "definitely", "differnt": "different", "exmaple": "example",
    "experiement": "experiment", "frequecny": "frequency", "hwo": "how",
    "infomation": "information", "measurment": "measurement", "presure": "pressure",
    "qusetion": "question", "recieve": "receive", "resistence": "resistance",
    "seperate": "separate", "teh": "the", "temperture": "temperature", "thier": "their",
    "tihs": "this", "wiht": "with", "writting": "writing"
  ]

  func correction(_ token: String) -> String? {
    // The language-free overload can accept an error as a foreign word.
    // Never replace learned words or anything accepted by either dictionary.
    guard !learned(token), codes.allSatisfy({ misspelled(token, $0) }) else { return nil }
    if english, let fix = Self.commonTypos[token] { return fix }
    for code in codes {
      if let value = replacement(token, code), value != token, value.allSatisfy(\.isLetter),
         !value.isEmpty, abs(value.count - token.count) <= 2 { return value }
    }
    return nil
  }

  func completion(_ partial: String) -> String? {
    guard !learned(partial) else { return nil }
    // Do not silently expand a finished word in either English dictionary.
    if english, let target = Self.studyStems[partial] { return target }
    guard codes.allSatisfy({ misspelled(partial, $0) }) else { return nil }
    if english, let word = Self.studyStems.values.filter({
      $0.count > partial.count && $0.hasPrefix(partial)
    }).min(by: { ($0.count, $0) < ($1.count, $1) }) {
      return word
    }
    for code in codes {
      if let result = completions(partial, code).first(where: {
        $0.count > partial.count && $0.count <= 42 && $0.hasPrefix(partial) && $0.allSatisfy(\.isLetter)
      }) { return result }
    }
    return nil
  }
}
