import Foundation

public enum Shelf: String, CaseIterable, Codable, Sendable {
    case finance = "Finance", travel = "Travel", notes = "Notes", pictures = "Pictures", audio = "Audio", movies = "Movies", archives = "Archives", documents = "Documents", review = "Needs review"
}

public struct Stamp: Codable, Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    public let size: Int64
    let seconds: Int
    let nanos: Int
    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanos = info.st_mtimespec.tv_nsec
    }
}

public struct Proposal: Codable, Identifiable, Sendable {
    public var id: String { original }
    public let original: String
    public var name: String {
        didSet { if name != oldValue { isAutoFileCandidate = false } }
    }
    public var shelf: Shelf {
        didSet { if shelf != oldValue { isAutoFileCandidate = false } }
    }
    public let reason: String
    public let stamp: Stamp
    public private(set) var isAutoFileCandidate = false
    private enum CodingKeys: String, CodingKey { case original, name, shelf, reason, stamp }
    public init(original: String, name: String, shelf: Shelf, reason: String, stamp: Stamp, isAutoFileCandidate: Bool = false) {
        self.original = original
        self.name = name
        self.shelf = shelf
        self.reason = reason
        self.isAutoFileCandidate = isAutoFileCandidate
        self.stamp = stamp
    }
}
public struct GroveError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public func fingerprint(_ url: URL) -> Stamp? {
    var info = stat()
    guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
    return Stamp(info)
}

/// Returns whether `name` is safe to use as one component of a local filename.
/// Callers that rename an existing file must additionally preserve its extension.
public func isValidFilename(_ name: String) -> Bool {
    !name.isEmpty
        && !name.hasPrefix(".")
        && name.utf8.count <= 255
        && name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters)) == nil
}

public func checkFolder(_ root: URL) throws {
    _ = try checkedEntries(in: root)
}

private func checkedEntries(in root: URL) throws -> [URL] {
    var info = stat()
    guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw GroveError("Choose a local directory.") }
    let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isHiddenKey])
    let markers = [".git", "Package.swift", "package.json", "Cargo.toml", "pyproject.toml", "go.mod"]
    let isProject = entries.contains { entry in
        let name = entry.lastPathComponent
        return markers.contains(name) || name.hasSuffix(".xcodeproj")
    }
    guard !isProject, !root.pathComponents.contains(where: { $0.hasSuffix(".app") }) else {
        throw GroveError("This folder belongs to a project or application. Choose a folder of loose files.")
    }
    return entries
}

public func checkedFiles(in root: URL) throws -> [URL] {
    try checkedEntries(in: root).filter { url in
        !url.lastPathComponent.hasPrefix(".")
            && (try? url.resourceValues(forKeys: [.isHiddenKey]))?.isHidden != true
    }
}
