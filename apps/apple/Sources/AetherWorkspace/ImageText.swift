import CoreGraphics
import CryptoKit
import Foundation
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Runs inside the import worker while the source's security scope is active.
public enum ImageText {
  public static func recognize(_ url: URL) -> String? {
    guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension) else { return nil }
    if type.conforms(to: .pdf) { return scanPages(url) }
    guard type.conforms(to: .image)
    else { return nil }
    return recognize(VNImageRequestHandler(url: url))
  }

  private static func recognize(_ handler: VNImageRequestHandler) -> String? {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    do {
      try handler.perform([request])
      let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: "\n")
      return text.isEmpty ? nil : text
    } catch {
      // The core still archives the image and can try desktop Tesseract.
      return nil
    }
  }

  private struct Scan: Encodable {
    enum CodingKeys: String, CodingKey {
      case originalDigest = "original_sha256"
      case pages
    }

    let originalDigest: String
    let pages: [String: String]
  }

  /// Only rasterise pages without a selectable text layer. A mixed document
  /// can contain both kinds of page. Limit work and retain one bitmap at a time.
  private static func scanPages(_ url: URL) -> String? {
    let limit = 64 * 1024 * 1024
    guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit,
      let file = try? FileHandle(forReadingFrom: url)
    else { return nil }
    defer { try? file.close() }
    guard let data = try? file.read(upToCount: limit + 1), data.count <= limit,
      let pdf = PDFDocument(data: data), !pdf.isLocked, pdf.allowsCopying,
      pdf.pageCount > 0, pdf.pageCount <= 2_000
    else { return nil }
    var pages: [String: String] = [:]
    var attempts = 0
    for i in 0..<min(128, pdf.pageCount) {
      if attempts == 16 || Task.isCancelled { break }
      autoreleasepool {
        guard let page = pdf.page(at: i), page.numberOfCharacters == 0,
          let ref = page.pageRef
        else { return }
        attempts += 1
        let crop = ref.getBoxRect(.cropBox)
        let rotated = ref.rotationAngle % 180 != 0
        let w = rotated ? crop.height : crop.width
        let h = rotated ? crop.width : crop.height
        guard w.isFinite, h.isFinite, w > 1, h > 1 else { return }
        let scale = min(3, 2200 / max(w, h))
        let width = max(1, Int(w * scale))
        let height = max(1, Int(h * scale))
        guard
          let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
          )
        else { return }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(rect)
        context.concatenate(
          ref.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(ref)
        guard let bitmap = context.makeImage(),
          let text = recognize(VNImageRequestHandler(cgImage: bitmap)), text.utf8.count <= 128_000
        else { return }
        pages[String(i + 1)] = text
      }
    }
    guard !pages.isEmpty else { return nil }
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard let bytes = try? JSONEncoder().encode(Scan(originalDigest: digest, pages: pages))
    else { return nil }
    return String(decoding: bytes, as: UTF8.self)
  }
}
