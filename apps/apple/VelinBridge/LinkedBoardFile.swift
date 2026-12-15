import Foundation
import Darwin

enum LinkedBoardFailure: LocalizedError {
    case unsafe, tooLarge, conflict, changedIdentity, busy

    var errorDescription: String? {
        switch self {
        case .unsafe: return "Choose a regular .engboard or .kadboard file in a local folder."
        case .tooLarge: return "This board exceeds the 16 MB inline editing limit."
        case .conflict: return "Another editor changed this drawing. Save your version as a copy to keep both."
        case .changedIdentity: return "The file now contains a different board. Reopen it before drawing."
        case .busy: return "Another writer is saving this board. Retry the save."
        }
    }
}

enum LinkedBoardFile {
    static let limit = 16 * 1024 * 1024

    static func validateLocation(_ url: URL) throws {
        guard url.isFileURL, ["engboard", "kadboard"].contains(url.pathExtension.lowercased()),
              url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path else {
            throw LinkedBoardFailure.unsafe
        }
    }

    static func read(_ url: URL) throws -> Data {
        try validateLocation(url)
        return try regularFileBytes(url)
    }

    /// Opens the file once to keep the regular-file check and bounded read on the same descriptor.
    static func regularFileBytes(_ url: URL) throws -> Data {
        guard url.isFileURL, url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path
        else { throw LinkedBoardFailure.unsafe }
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? h.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw LinkedBoardFailure.unsafe }
        guard info.st_size <= limit else { throw LinkedBoardFailure.tooLarge }
        let data = try h.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw LinkedBoardFailure.tooLarge }
        return data
    }

    static func withLock<T>(_ url: URL, _ work: () throws -> T) throws -> T {
        try validateLocation(url)
        let lock = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".velin-lock")
        let fd = Darwin.open(lock.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw LinkedBoardFailure.unsafe }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw LinkedBoardFailure.busy }
        defer { flock(fd, LOCK_UN) }
        return try work()
    }

    /// All linked writers acquire the same lock, then compare against the latest file.
    /// Nonoverlapping stroke appends commute. Edits to older objects require an unchanged base.
    static func save(_ local: Board, base: Data, to url: URL) throws -> (Board, Data) {
        try withLock(url) {
            let existing = try read(url)
            let original = try BoardFile.decode(base)
            let latest = existing == base ? original : try BoardFile.decode(existing)
            guard local.id == original.id, latest.id == original.id else { throw LinkedBoardFailure.changedIdentity }
            var candidate = local
            if existing != base, latest != original {
                var localHeader = local, originalHeader = original
                localHeader.elements = []; originalHeader.elements = []
                localHeader.modified = originalHeader.modified
                guard localHeader == originalHeader, local.elements.starts(with: original.elements) else {
                    throw LinkedBoardFailure.conflict
                }
                candidate = latest
                let known = Dictionary(uniqueKeysWithValues: latest.elements.map { ($0.id, $0) })
                for new in local.elements.dropFirst(original.elements.count) {
                    if let same = known[new.id] {
                        guard same == new else { throw LinkedBoardFailure.conflict }
                    } else { candidate.elements.append(new) }
                }
                candidate.modified = max(local.modified, latest.modified)
            }
            let merged = try preserveExtraFields(in: existing, old: latest, new: candidate)
            guard merged.count <= limit else { throw LinkedBoardFailure.tooLarge }
            try merged.write(to: url, options: .atomic)
            return (candidate, merged)
        }
    }

    static func recovery(_ board: Board, base: Data) throws -> Data {
        try preserveExtraFields(in: base, old: BoardFile.decode(base), new: board)
    }

    /// Preserve extra board/object keys when another version of Velin supplies them.
    private static func preserveExtraFields(in data: Data, old: Board, new: Board) throws -> Data {
        typealias Object = [String: Any]
        func object(_ data: Data) throws -> Object {
            guard let value = try JSONSerialization.jsonObject(with: data) as? Object else { throw LinkedBoardFailure.unsafe }
            return value
        }
        let before = try object(BoardFile.encode(old))
        let after = try object(BoardFile.encode(new))
        var disk = try object(data)
        func patch(_ raw: Object, from: Object, to: Object, skip: String? = nil) -> Object {
            var result = raw
            for key in Set(from.keys).union(to.keys) where key != skip {
                if let a = from[key] as? NSObject, let b = to[key] as? NSObject, a.isEqual(b) { continue }
                result[key] = to[key]
            }
            return result
        }
        func byID(_ items: [Object]) -> [String: Object] {
            var map: [String: Object] = [:]
            for item in items { if let id = item["id"] as? String { map[id.lowercased()] = item } }
            return map
        }
        let originals = byID(before["elements"] as? [Object] ?? [])
        let preserved = byID(disk["elements"] as? [Object] ?? [])
        disk = patch(disk, from: before, to: after, skip: "elements")
        disk["elements"] = (after["elements"] as? [Object] ?? []).map { value in
            let id = (value["id"] as? String)?.lowercased() ?? ""
            guard let raw = preserved[id], let previous = originals[id] else { return value }
            return patch(raw, from: previous, to: value)
        }
        return try JSONSerialization.data(withJSONObject: disk, options: [.sortedKeys])
    }
}

public enum VelinLinked {
    public enum Paper {
        case grid, dots, lines, blank, isometric, dark, blueprint
        var kind: BackgroundKind {
            switch self {
            case .grid: return .grid
            case .dots: return .dots
            case .lines: return .lined
            case .blank: return .plain
            case .isometric: return .isometric
            case .dark: return .dark
            case .blueprint: return .blueprint
            }
        }
    }

    public static func create(at url: URL, title: String, paper: Paper = .grid, showingForces: Bool = false) throws {
        try LinkedBoardFile.validateLocation(url)
        var board = Board()
        board.title = title
        board.background = paper.kind
        board.width = 1200; board.height = 650
        if showingForces {
            board.elements = BoardStencil.forces.components(at: CGPoint(x: 600, y: 325), scale: 1.35)
        }
        let data = try BoardFile.encode(board)
        try data.write(to: url, options: .withoutOverwriting)
    }

    public static func validatedBytes(at url: URL) throws -> Data {
        let data = try LinkedBoardFile.read(url)
        _ = try BoardFile.decode(data)
        return data
    }
}
