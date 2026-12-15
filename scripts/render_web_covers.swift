import SwiftUI

// Compile with apps/apple/Demo/CoverArt.swift on macOS. Pass a fresh output
// directory, then compress the lossless images with cwebp for GitHub Pages.
@main struct WebCovers {
  @MainActor static func main() throws {
    guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileWriteInvalidFileName) }
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for picture in PageCover.pictures {
      let renderer = ImageRenderer(content: CoverArt(picture: picture).frame(width: 640, height: 146))
      renderer.scale = 2
      guard let image = renderer.cgImage,
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
      else { throw CocoaError(.fileWriteUnknown) }
      try png.write(to: directory.appendingPathComponent(picture.rawValue + ".png"), options: .withoutOverwriting)
    }
  }
}
