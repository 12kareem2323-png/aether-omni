import Foundation
import CoreFoundation

/// Converts Excalidraw's documented JSON scene format to Velin's editable model.
/// The caller keeps the input bytes beside the derived board for features unique to Excalidraw.
public struct VelinSketchImport {
    public let original: Data
    public let board: Data
    public let report: String
}

private struct SceneImportError: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { "Couldn’t import this Excalidraw drawing. " + reason }
}

extension VelinLinked {
    public static func readExcalidraw(at url: URL) throws -> VelinSketchImport {
        guard url.pathExtension.lowercased() == "excalidraw" else { throw SceneImportError("Choose a .excalidraw JSON export.") }
        let data = try LinkedBoardFile.regularFileBytes(url)
        return try ExcalidrawScene.convert(data, title: url.deletingPathExtension().lastPathComponent)
    }
}

private enum ExcalidrawScene {
    typealias Object = [String: Any]
    static let supported: Set<String> = ["rectangle", "ellipse", "freedraw", "line", "arrow", "text"]

    static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    static func color(_ string: String) -> InkColor? {
        if string == "transparent" { return InkColor(r: 0, g: 0, b: 0, a: 0) }
        guard string.hasPrefix("#") else { return nil }
        var hex = String(string.dropFirst())
        if hex.count == 3 || hex.count == 4 { hex = hex.map { String(repeating: $0, count: 2) }.joined() }
        if hex.count == 6 { hex += "ff" }
        guard hex.count == 8, let rgba = UInt32(hex, radix: 16) else { return nil }
        return InkColor(r: Double((rgba >> 24) & 255) / 255, g: Double((rgba >> 16) & 255) / 255,
                        b: Double((rgba >> 8) & 255) / 255, a: Double(rgba & 255) / 255)
    }

    static func convert(_ data: Data, title: String) throws -> VelinSketchImport {
        guard let scene = try JSONSerialization.jsonObject(with: data) as? Object,
              scene["type"] as? String == "excalidraw", number(scene["version"]) == 2,
              let objects = scene["elements"] as? [Object] else {
            throw SceneImportError("Choose a version 2 Excalidraw JSON scene export.")
        }
        guard objects.count <= 10_000 else { throw SceneImportError("The import limit is 10,000 elements.") }
        var board = Board()
        board.title = title
        board.background = .plain
        var skipped: [String: Int] = [:], warnings = Set<String>()
        var skippedDeleted = 0, converted = 0, pointCount = 0
        for item in objects {
            if item["isDeleted"] as? Bool == true { skippedDeleted += 1; continue }
            let type = item["type"] as? String ?? ""
            guard supported.contains(type) else {
                // Keep arbitrary input text out of the Markdown report.
                let known = ["image", "diamond", "frame", "magicframe", "embeddable", "iframe", "selection"]
                skipped[known.contains(type) ? type : "unknown element", default: 0] += 1
                continue
            }
            do {
                let element = try element(item, type: type, warnings: &warnings)
                pointCount += element.points.count
                guard pointCount <= 100_000 else { throw SceneImportError("The import limit is 100,000 points.") }
                board.elements.append(element)
                converted += 1
            } catch let failure as Unrepresentable {
                skipped[type + " (" + failure.description + ")", default: 0] += 1
            }
        }
        let omissions = skipped.sorted { $0.key < $1.key }.map { "\($0.value) × \($0.key)" }.joined(separator: ", ")
        guard converted > 0 || (skipped.isEmpty && objects.isEmpty) else {
            throw SceneImportError("There are no supported visible elements." + (omissions.isEmpty ? "" : " Skipped " + omissions + "."))
        }
        // Excalidraw uses an infinite coordinate plane. Preserve distances but position the imported ink on paper.
        if !board.elements.isEmpty {
            let bounds = board.elements.reduce(CGRect.null) { result, element in
                let box = element.bounds
                let transform = CGAffineTransform(translationX: box.midX, y: box.midY)
                    .rotated(by: element.rotation * .pi / 180).translatedBy(x: -box.midX, y: -box.midY)
                return result.union(box.applying(transform))
            }
            guard bounds.width + 64 <= 30_000, bounds.height + 64 <= 30_000 else {
                throw SceneImportError("This drawing exceeds Velin's 30,000-point page size.")
            }
            for index in board.elements.indices { board.elements[index].translate(dx: 32 - bounds.minX, dy: 32 - bounds.minY) }
            board.width = max(480, bounds.width + 64)
            board.height = max(320, bounds.height + 64)
        }
        var report = "Excalidraw import · \(converted) editable " + (converted == 1 ? "element." : "elements.")
        if !omissions.isEmpty { report += " Skipped " + omissions + "." }
        if skippedDeleted > 0 { report += " Ignored \(skippedDeleted) deleted." }
        if !warnings.isEmpty { report += " Simplified " + warnings.sorted().joined(separator: ", ") + "." }
        report += " The original retains Excalidraw styling, scene settings and metadata."
        board.notes = report
        let bytes = try BoardFile.encode(board)
        guard bytes.count <= LinkedBoardFile.limit else { throw LinkedBoardFailure.tooLarge }
        return VelinSketchImport(original: data, board: bytes, report: report)
    }

    struct Unrepresentable: Error { let description: String; init(_ description: String) { self.description = description } }

    static func element(_ object: Object, type: String, warnings: inout Set<String>) throws -> DrawingElement {
        guard let x = number(object["x"]), let y = number(object["y"]),
              let width = number(object["width"]), let height = number(object["height"]),
              width >= 0, height >= 0, [x, y, width, height].allSatisfy({ abs($0) <= 1_000_000 }) else {
            throw Unrepresentable("invalid bounds")
        }
        let origin = InkPoint(x: x, y: y)
        var points = [origin, InkPoint(x: x + width, y: y + height)]
        var kind: DrawingElement.Kind
        switch type {
        case "rectangle": kind = .rectangle
        case "ellipse": kind = .ellipse
        case "text": kind = .text; points = [origin]
        default:
            guard let raw = object["points"] as? [[Any]], !raw.isEmpty, raw.count <= 100_000,
                  type == "freedraw" || raw.count >= 2 else { throw Unrepresentable("invalid path") }
            let pressures = object["pressures"] as? [Double] ?? []
            if !pressures.isEmpty, pressures.count != raw.count { warnings.insert("pressure samples") }
            points = try raw.enumerated().map { offset, pair in
                guard pair.count == 2, let dx = number(pair[0]), let dy = number(pair[1]),
                      abs(x + dx) <= 1_000_000, abs(y + dy) <= 1_000_000 else { throw Unrepresentable("invalid point") }
                let pressure = pressures.indices.contains(offset) ? pressures[offset] : 1
                guard (0...1).contains(pressure) else { throw Unrepresentable("invalid pressure") }
                return InkPoint(x: x + dx, y: y + dy, pressure: pressure)
            }
            if type == "freedraw" { kind = .stroke }
            else if points.count > 2 {
                kind = .stroke
                if type == "arrow" { warnings.insert("multi-point arrows to paths without arrowheads") }
                else { warnings.insert("multi-point lines to ink paths") }
            } else {
                let start = object["startArrowhead"] as? String
                let end = object["endArrowhead"] as? String
                kind = type == "arrow" && (start != nil || end != nil) ? .arrow : .line
                if start != nil && end == nil { points.reverse() }
                if let start, start != "arrow" || end != nil { warnings.insert("arrowheads") }
                if let end, end != "arrow" { warnings.insert("arrowheads") }
            }
        }
        var element = DrawingElement(kind: kind, points: points)
        guard let color = color(object["strokeColor"] as? String ?? "#1b1b1f") else { throw Unrepresentable("unsupported colour") }
        element.color = color
        let opacity = number(object["opacity"]) ?? 100
        let penWidth = number(object["strokeWidth"]) ?? 1
        guard (0...100).contains(opacity), penWidth > 0, penWidth <= 1000 else { throw Unrepresentable("invalid pen style") }
        element.color.a *= opacity / 100
        element.width = penWidth
        let rotation = number(object["angle"]) ?? 0
        guard abs(rotation) <= 2 * .pi + 0.001 else { throw Unrepresentable("invalid rotation") }
        element.rotation = rotation * 180 / .pi
        element.locked = object["locked"] as? Bool == true
        switch object["strokeStyle"] as? String {
        case "dashed": element.dash = "Dashed"
        case "dotted": element.dash = "Dotted"
        case .none, "solid": break
        default: warnings.insert("line style")
        }
        if kind == .stroke && element.dash != "Solid" { warnings.insert("ink dash pattern") }
        if type == "freedraw", let p = object["pressures"] as? [Double], !p.isEmpty,
           object["simulatePressure"] as? Bool != true {
            element.pen = .fountain
            element.brushSettings = BrushSettings(minWidth: penWidth * 0.25, maxWidth: penWidth, minOpacity: 1)
        }
        if let background = object["backgroundColor"] as? String, background != "transparent" {
            element.fill = kind == .rectangle || kind == .ellipse
            warnings.insert("fill colour and texture")
        }
        if kind == .text {
            guard let text = object["text"] as? String, text.utf8.count <= 65_536,
                  let size = number(object["fontSize"]), size > 0, size <= 1000 else { throw Unrepresentable("invalid text") }
            element.text = text; element.fontSize = size; warnings.insert("text layout and font")
        }
        if (number(object["roughness"]) ?? 0) > 0 { warnings.insert("rough outlines") }
        if object["roundness"] is Object { warnings.insert("rounded corners") }
        if (object["groupIds"] as? [Any])?.isEmpty == false || object["frameId"] is String { warnings.insert("grouping and frames") }
        if object["startBinding"] is Object || object["endBinding"] is Object || object["containerId"] is String ||
            (object["boundElements"] as? [Any])?.isEmpty == false { warnings.insert("element bindings") }
        if object["link"] is String { warnings.insert("element links") }
        return element
    }
}
