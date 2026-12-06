import Foundation
import UniformTypeIdentifiers
import Vision

/// Runs inside the import worker while the source's security scope is active.
public enum ImageText {
  public static func recognize(_ url: URL) -> String? {
    guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension),
      type.conforms(to: .image)
    else { return nil }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    do {
      try VNImageRequestHandler(url: url).perform([request])
      let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: "\n")
      return text.isEmpty ? nil : text
    } catch {
      // The core still archives the image and can try desktop Tesseract.
      return nil
    }
  }
}
