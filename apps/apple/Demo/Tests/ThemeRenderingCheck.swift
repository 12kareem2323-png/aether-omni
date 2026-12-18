import AppKit
import CryptoKit
import SwiftUI

/// Render the actual Mac components. This is also the source of the website's
/// artwork, so a new cover can be checked before shipping it in either place.
@main struct ThemeRenderingCheck {
  @MainActor static func render<V: View>(_ view: V, scheme: ColorScheme, scale: CGFloat = 1) throws -> Data {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
    renderer.scale = scale
    let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!
    var rendered: CGImage?
    appearance.performAsCurrentDrawingAppearance {
      rendered = renderer.cgImage
    }
    guard let image = rendered, image.width > 24, image.height > 24,
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    return png
  }

  @MainActor static func main() throws {
    let output = ProcessInfo.processInfo.environment["AETHER_RENDER_THEMES"].map {
      URL(fileURLWithPath: $0, isDirectory: true)
    }
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    var images = Set<Data>()
    for scheme: ColorScheme in [.light, .dark] {
      let mode = scheme == .dark ? "dark" : "light"
      for size: CGFloat in [29, 38] {
        var logos = Set<Data>()
        for (index, tool) in StudyMark.Tool.allCases.enumerated() {
          let mark = StudyMark(tool, size: size).environment(\.calmNotebook, true)
            .padding(4).background(scheme == .dark ? Color.black : Color.white)
          let png = try render(mark, scheme: scheme, scale: 2)
          precondition(png.count > 320 && logos.insert(Data(SHA256.hash(data: png))).inserted)
          if let output {
            try png.write(to: output.appendingPathComponent("mark-\(mode)-\(Int(size))-\(index).png"), options: .atomic)
          }
        }
      }
      for item in NoteTheme.allCases {
        let art = ThemeIllustration(look: StudioLook(preset: item)).frame(width: 230, height: 138)
        let data = try render(art, scheme: scheme, scale: 1.5)
        precondition(data.count > 1500, item.rawValue)
        precondition(images.insert(Data(SHA256.hash(data: data))).inserted, "Duplicate \(mode) art for \(item)")
        if let output {
          try data.write(to: output.appendingPathComponent("\(item)-\(mode).png"), options: .atomic)
        }
      }
      let grid = Grid(horizontalSpacing: 10, verticalSpacing: 10) {
        ForEach(NoteTheme.Collection.allCases) { family in
          GridRow {
            ForEach(NoteTheme.matching("", in: family)) { theme in
              ThemeCover(look: StudioLook(preset: theme), selected: false).frame(width: 155)
            }
          }
        }
      }.padding(12).background(scheme == .dark ? Color.black : Color.white)
      let data = try render(grid, scheme: scheme, scale: 1.4)
      precondition(data.count > 36000)
      if let output {
        try data.write(to: output.appendingPathComponent("gallery-\(mode).png"), options: .atomic)
      }
    }
    print("PASS \(images.count) distinct illustrated covers plus light and dark theme galleries rendered in SwiftUI")
  }
}
