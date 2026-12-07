import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CryptoKit
import Darwin

enum BoardFileError: LocalizedError {
    case invalid(String)
    case tooLarge
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "This drawing can't be opened or saved: \(reason)"
        case .tooLarge: return "This drawing file is larger than the supported 256 MB limit. The original file has been kept."
        case .unsupportedVersion(let version): return "This drawing uses file version \(version). This app supports version 1. The original file has been kept."
        }
    }
}

/// Validates file input before it reaches the renderer. It never edits the input.
enum BoardFile {
    static let maximumBytes = 256 * 1024 * 1024
    static let maximumTotalImageBytes = 128 * 1024 * 1024
    static let projectType = UTType(exportedAs: "com.engineeringboard.drawing", conformingTo: .json)

    static func validate(_ board: Board) throws {
        guard board.version == 1 else { throw BoardFileError.unsupportedVersion(board.version) }
        guard board.width.isFinite, board.height.isFinite,
              board.width >= 1, board.height >= 1, board.width <= 30_000, board.height <= 30_000 else {
            throw BoardFileError.invalid("the canvas dimensions must be between 1 and 30,000 drawing points.")
        }
        guard board.pointsPerMM.isFinite, (0.01...1_000_000).contains(board.pointsPerMM),
              board.scaleDenominator.isFinite, (0.001...1_000_000).contains(board.scaleDenominator),
              board.gridSpacing.isFinite, (1...1_000_000).contains(board.gridSpacing) else {
            throw BoardFileError.invalid("the drawing scale or grid spacing is not valid.")
        }
        guard board.elements.count <= 100_000 else { throw BoardFileError.invalid("there are too many objects.") }
        var totalPoints = 0
        var totalImageBytes = 0
        var identifiers = Set<UUID>()
        for element in board.elements {
            if let imageData = element.imageData {
                totalImageBytes += imageData.count
                guard totalImageBytes <= maximumTotalImageBytes else {
                    throw BoardFileError.invalid("embedded images exceed the 128 MB per-drawing limit.")
                }
                do { try SafeImage.validate(imageData) }
                catch { throw BoardFileError.invalid(error.localizedDescription) }
            }
            if let sketch = element.sketch3D {
                guard element.kind == .image, element.imageData != nil else {
                    throw BoardFileError.invalid("an editable 3D scene must belong to an image object.")
                }
                try Sketch3DFile.validate(sketch)
            }
            guard identifiers.insert(element.id).inserted else {
                throw BoardFileError.invalid("two objects have the same identifier.")
            }
            totalPoints += element.points.count
            guard totalPoints <= 2_000_000 else { throw BoardFileError.invalid("there are too many pen points.") }
            guard element.width.isFinite, element.width > 0, element.width <= 1_000,
                  element.fontSize.isFinite, element.fontSize > 0, element.fontSize <= 1_000,
                  element.rotation.isFinite else {
                throw BoardFileError.invalid("an object has an invalid pen width, text size or rotation.")
            }
            let channels = [element.color.r, element.color.g, element.color.b, element.color.a]
            guard channels.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
                throw BoardFileError.invalid("an object has an invalid colour.")
            }
            if let brush = element.brushSettings {
                guard brush.minWidth.isFinite, brush.maxWidth.isFinite,
                      brush.minWidth > 0, brush.maxWidth >= brush.minWidth, brush.maxWidth <= 1_000,
                      brush.opacity.isFinite, (0...1).contains(brush.opacity),
                      brush.minOpacity.isFinite, brush.maxOpacity.isFinite,
                      (0...1).contains(brush.minOpacity), (brush.minOpacity...1).contains(brush.maxOpacity),
                      brush.pressureGamma.isFinite, (0.15...4).contains(brush.pressureGamma),
                      brush.textureScale.isFinite, (0.1...5).contains(brush.textureScale) else {
                    throw BoardFileError.invalid("an object has invalid brush or pressure settings.")
                }
            }
            guard element.points.allSatisfy({
                $0.x.isFinite && $0.y.isFinite && abs($0.x) <= 1_000_000 && abs($0.y) <= 1_000_000 &&
                $0.pressure.isFinite && (0...1).contains($0.pressure) && $0.tiltX.isFinite && $0.tiltY.isFinite &&
                ($0.velocity == nil || ($0.velocity!.isFinite && $0.velocity! >= 0))
                && ($0.rawPressure == nil || ($0.rawPressure!.isFinite && (0...1).contains($0.rawPressure!)))
                && ($0.inputDeviceKey == nil || $0.inputDeviceKey!.utf8.count <= 255)
            }) else {
                throw BoardFileError.invalid("an object contains invalid coordinates or pressure values.")
            }
        }
    }

    static func encode(_ board: Board) throws -> Data {
        try validate(board)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(board)
        guard data.count <= maximumBytes else { throw BoardFileError.tooLarge }
        return data
    }

    static func read(from url: URL) throws -> Board {
        try decode(data(from: url))
    }

    static func data(from url: URL) throws -> Data {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumBytes else { throw BoardFileError.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= maximumBytes else { throw BoardFileError.tooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> Board {
        guard data.count <= maximumBytes else { throw BoardFileError.tooLarge }
        let board = try JSONDecoder().decode(Board.self, from: data)
        try validate(board)
        return board
    }

    static func filename(for title: String, extension suffix: String) -> String {
        let prohibited = CharacterSet(charactersIn: "/\\:\0").union(.controlCharacters)
        let cleaned = title.components(separatedBy: prohibited).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleaned.isEmpty ? "Drawing" : String(cleaned.prefix(120))).\(suffix)"
    }
}

