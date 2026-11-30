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
    private static let journalName = ".foliogrove-history.json"

    static func locked<T>(_ root: URL, _ body: (Int32, inout [Batch]) throws -> T) throws -> T {
        try checkFolder(root)
        return try openLocked(root, body)
    }

    private static func openLocked<T>(_ root: URL, _ body: (Int32, inout [Batch]) throws -> T) throws -> T {
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw GroveError("Choose a local directory.") }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw GroveError("Cannot open folder.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw GroveError("Another sort is in progress.") }
        var batches = try readJournal(from: fd)
        return try body(fd, &batches)
    }

    public static func history(_ root: URL) throws -> [Batch] { try openLocked(root) { _, batches in batches } }

    private static func readJournal(from root: Int32) throws -> [Batch] {
        let journal = openat(root, journalName, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        if journal < 0 {
            if errno == ENOENT { return [] }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(journal) }

        var info = stat()
        guard fstat(journal, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard info.st_mode & S_IFMT == S_IFREG else { throw GroveError("Invalid history file.") }
        let data = try FileHandle(fileDescriptor: journal, closeOnDealloc: false).readToEnd() ?? Data()
        return try JSONDecoder().decode([Batch].self, from: data)
    }

    static func save(_ batches: [Batch], in root: Int32) throws {
        let data = try JSONEncoder().encode(batches)
        let temporaryName = ".foliogrove-history-" + UUID().uuidString + ".tmp"
        let temporary = openat(root, temporaryName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard temporary >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var renamed = false
        defer {
            if !renamed { _ = unlinkat(root, temporaryName, 0) }
        }

        let handle = FileHandle(fileDescriptor: temporary, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.close()
        guard renameat(root, temporaryName, root, journalName) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        renamed = true
    }

    private static func matches(_ fd: Int32, _ name: String, _ stamp: Stamp) -> Bool {
        var info = stat()
        return fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 && info.st_mode & S_IFMT == S_IFREG && info.st_flags & UInt32(SF_DATALESS) == 0 && Stamp(info) == stamp
    }

    private static func validateNames(_ file: Proposal) throws {
        guard isValidFilename(file.name), isValidFilename(file.original), file.shelf != .review,
              URL(fileURLWithPath: file.name).pathExtension == URL(fileURLWithPath: file.original).pathExtension else { throw GroveError("Choose a valid filename with the original extension and a collection.") }
    }

    private static func move(_ file: Proposal, root: Int32, undo: Bool) throws {
        if undo { try validateNames(file) }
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
            if errno == EEXIST {
                if undo { throw GroveError("“" + new + "” already exists in this folder. Move or rename the existing file, then retry Undo batch in History.") }
                throw GroveError("“" + shelf + "/" + new + "” already exists. Change the proposed filename for “" + old + "”, then try again.")
            }
            throw GroveError("Could not move " + old + " to " + new + ": " + String(cString: strerror(errno)))
        }
    }

    /// Reject plan conflicts that are knowable before recording an intent or moving a file.
    public static func validate(_ files: [Proposal], in root: URL) throws {
        let caseSensitive = try root.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames == true
        func key(_ name: String) -> String { caseSensitive ? name : name.lowercased() }
        var originals = Set<String>()
        var destinations = Set<String>()
        for file in files {
            try validateNames(file)
            guard originals.insert(key(file.original)).inserted else {
                throw GroveError("The filing plan lists “" + file.original + "” more than once. Review the plan and try again.")
            }
            let destination = file.shelf.rawValue + "/" + file.name
            guard destinations.insert(key(destination)).inserted else {
                throw GroveError("The filing plan uses “" + destination + "” more than once. Change one proposed filename or collection, then try again.")
            }
        }
    }

    public static func apply(_ files: [Proposal], in root: URL, automatically: Bool = false) throws {
        guard !files.isEmpty else { return }
        if automatically && !files.allSatisfy(\.isAutoFileCandidate) {
            throw GroveError("Automatic filing requires a confident local decision for every file.")
        }
        try validate(files, in: root)
        try locked(root) { fd, batches in
            batches.append(Batch(id: UUID(), date: Date(), files: files, automatic: automatically ? true : nil))
            let index = batches.count - 1
            try save(batches, in: fd)
            for (offset, file) in files.enumerated() {
                do { try move(file, root: fd, undo: false) }
                catch {
                    batches[index].files.removeSubrange(offset...)
                    if offset == 0 { batches.removeLast() }
                    try save(batches, in: fd)
                    if offset > 0 {
                        throw GroveError("Filed " + String(offset) + " of " + String(files.count) + " files. You can undo those moves in History.\n\n" + error.localizedDescription)
                    }
                    throw error
                }
            }
        }
    }

    public static func undo(_ root: URL, batch id: UUID? = nil) throws {
        try locked(root) { fd, batches in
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
            let restored = batches[i].files.count - unresolved.count
            if unresolved.isEmpty { batches.remove(at: i) }
            else { batches[i].files = unresolved.reversed() }
            try save(batches, in: fd)
            if let firstError {
                if restored > 0 {
                    throw GroveError(String(restored) + " restored. " + String(unresolved.count) + " still in History.\n\n" + firstError.localizedDescription)
                }
                throw firstError
            }
        }
    }

    /// Restores one recorded file and removes only that file from its batch.
    public static func undo(_ root: URL, batch id: UUID, file original: String) throws {
        try locked(root) { fd, batches in
            guard let batchIndex = batches.firstIndex(where: { $0.id == id }),
                  let fileIndex = batches[batchIndex].files.firstIndex(where: { $0.original == original }) else {
                throw GroveError("No file to restore.")
            }
            try move(batches[batchIndex].files[fileIndex], root: fd, undo: true)
            batches[batchIndex].files.remove(at: fileIndex)
            if batches[batchIndex].files.isEmpty { batches.remove(at: batchIndex) }
            try save(batches, in: fd)
        }
    }
}
