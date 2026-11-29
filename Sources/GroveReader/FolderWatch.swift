import Foundation
import GroveCore

/// Changes that make a folder worth refreshing. `stable` contains only files
/// that arrived after the watch began and survived one unchanged poll.
public struct WatchChanges: Sendable {
    public let stable: [String: Stamp]

    public init(stable: [String: Stamp]) {
        self.stable = stable
    }
}

/// A deliberately small, caller-driven watcher for a folder of loose files.
/// It does not follow replacements: a different directory at the same path is
/// treated as unsafe rather than as a continuation of the old watch.
public struct FolderWatch: Sendable {
    private struct FolderIdentity: Equatable, Sendable {
        let device: Int32
        let inode: UInt64

        init?(_ url: URL) {
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
            device = info.st_dev
            inode = info.st_ino
        }
    }

    private let folder: URL
    private let identity: FolderIdentity
    private let baselineNames: Set<String>
    private var previous: [String: Stamp]
    private var settled: [String: Stamp]

    /// Captures the current eligible files as a baseline. They never become
    /// automatic filing candidates, even if they are later modified.
    public init(folder: URL) throws {
        try checkFolder(folder)
        guard let identity = FolderIdentity(folder) else { throw GroveError("Choose a local directory.") }
        let snapshot = try Self.snapshot(folder)
        self.folder = folder
        self.identity = identity
        baselineNames = Set(snapshot.keys)
        previous = snapshot
        settled = snapshot
    }

    /// Polls once. A non-nil empty change set means an existing file stabilized
    /// after modification, or a file disappeared, so callers can refresh their
    /// review state without treating it as a new automatic candidate.
    public mutating func poll() throws -> WatchChanges? {
        try checkFolder(folder)
        guard FolderIdentity(folder) == identity else {
            throw GroveError("The watched folder changed. Choose it again.")
        }
        let current = try Self.snapshot(folder)
        var shouldRefresh = previous.keys.contains { current[$0] == nil }
        var stable: [String: Stamp] = [:]

        settled = settled.filter { current[$0.key] != nil }
        for (name, stamp) in current where previous[name] == stamp && settled[name] != stamp {
            if settled[name] == nil && !baselineNames.contains(name) { stable[name] = stamp }
            settled[name] = stamp
            shouldRefresh = true
        }
        previous = current
        return shouldRefresh ? WatchChanges(stable: stable) : nil
    }

    private static func snapshot(_ folder: URL) throws -> [String: Stamp] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey],
            options: [.skipsHiddenFiles]
        )
        return Dictionary(uniqueKeysWithValues: urls.compactMap { url in
            Reader.eligibleStamp(url).map { (url.lastPathComponent, $0) }
        })
    }
}
