import Foundation
import Darwin

public struct Batch: Codable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public var files: [Proposal]
    var automatic: Bool? = nil
    public var wasAutomatic: Bool { automatic == true }
}

public enum Library {
    static func valid(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name.utf8.count <= 255 && name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters)) == nil
    }

    private static func locked<T>(_ root: URL, _ body: (Int32, URL, inout [Batch]) throws -> T) throws -> T {
        try checkFolder(root)
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw GroveError("Cannot open folder.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw GroveError("Another sort is in progress.") }
        let journal = root.appendingPathComponent(".foliogrove-history.json")
        var batches: [Batch] = []
        var info = stat()
        if lstat(journal.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFREG else { throw GroveError("Invalid history file.") }
            batches = try JSONDecoder().decode([Batch].self, from: Data(contentsOf: journal))
        } else if errno != ENOENT { throw POSIXError(.EACCES) }
        return try body(fd, journal, &batches)
    }

    public static func history(_ root: URL) throws -> [Batch] { try locked(root) { _, _, batches in batches } }

    private static func save(_ batches: [Batch], _ url: URL) throws {
        try JSONEncoder().encode(batches).write(to: url, options: .atomic)
    }

    private static func matches(_ fd: Int32, _ name: String, _ stamp: Stamp) -> Bool {
        var info = stat()
        return fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_flags & UInt32(SF_DATALESS) == 0 && Stamp(info) == stamp
    }

    private static func move(_ file: Proposal, root: Int32, undo: Bool) throws {
        guard valid(file.name), valid(file.original), file.shelf != .review,
              URL(fileURLWithPath: file.name).pathExtension == URL(fileURLWithPath: file.original).pathExtension else { throw GroveError("Choose a valid filename with the original extension and a collection.") }
        let shelf = file.shelf.rawValue
        if !undo && mkdirat(root, shelf, 0o755) != 0 && errno != EEXIST { throw POSIXError(.EACCES) }
        let dir = openat(root, shelf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        if dir < 0 && undo && errno == ENOENT && matches(root, file.original, file.stamp) { return }
        guard dir >= 0 else { throw GroveError("Cannot open collection " + shelf + ".") }
        defer { close(dir) }
        let (from, to, old, new) = undo ? (dir, root, file.name, file.original) : (root, dir, file.original, file.name)
        guard matches(from, old, file.stamp) else {
            if undo && matches(to, new, file.stamp) { return }
            throw GroveError("File changed or moved: " + old)
        }
        guard renameatx_np(from, old, to, new, UInt32(RENAME_EXCL)) == 0 else {
            throw GroveError("Could not move " + old + " to " + new + ": " + String(cString: strerror(errno)))
        }
    }

    public static func apply(_ files: [Proposal], in root: URL, automatically: Bool = false) throws {
        guard !files.isEmpty else { return }
        if automatically && !files.allSatisfy(\.isAutoFileCandidate) {
            throw GroveError("Automatic filing requires a confident local decision for every file.")
        }
        try locked(root) { fd, journal, batches in
            batches.append(Batch(id: UUID(), date: Date(), files: files, automatic: automatically ? true : nil))
            let index = batches.count - 1
            try save(batches, journal)
            for (offset, file) in files.enumerated() {
                do { try move(file, root: fd, undo: false) }
                catch {
                    batches[index].files.removeSubrange(offset...)
                    if offset == 0 { batches.removeLast() }
                    try save(batches, journal)
                    throw error
                }
            }
        }
    }

    public static func undo(_ root: URL, batch id: UUID? = nil) throws {
        try locked(root) { fd, journal, batches in
            guard let i = batches.lastIndex(where: { id == nil || $0.id == id }) else { throw GroveError("No batch to restore.") }
            var unresolved: [Proposal] = []
            var firstError: Error?
            for file in batches[i].files.reversed() {
                do { try move(file, root: fd, undo: true) }
                catch {
                    unresolved.append(file)
                    firstError = firstError ?? error
                }
            }
            if unresolved.isEmpty { batches.remove(at: i) }
            else { batches[i].files = unresolved.reversed() }
            try save(batches, journal)
            if let firstError { throw firstError }
        }
    }
}
