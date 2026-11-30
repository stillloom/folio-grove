import CryptoKit
import Darwin
import Foundation

/// A read-only set of files whose contents are exactly the same.
///
/// `files` always comes from the proposals supplied to `DuplicateInspector`;
/// the inspector never discovers or proposes files outside that displayed set.
public struct DuplicateGroup: Identifiable, Sendable {
    public let files: [Proposal]

    public var id: String { files.first?.original ?? "" }

    public init(files: [Proposal]) {
        self.files = files
    }
}

/// Finds duplicate *contents* among an explicitly supplied set of proposals.
///
/// This type only reads files.  It reuses Grove's loose-folder checks, rejects
/// symlinks and stale files, and verifies matching SHA-256 candidates byte for
/// byte before returning a group.
public struct DuplicateInspector: Sendable {
    public init() {}

    /// Inspects only `displayedProposals`, never every file in `root` by default.
    /// Files that changed since their proposal was created are omitted rather than
    /// presented as a cleanup candidate. Cancelling the caller stops the
    /// background inspection promptly.
    public func inspect(displayedProposals: [Proposal], in root: URL) async throws -> [DuplicateGroup] {
        let worker = Task.detached(priority: .utility) {
            try Self.inspectSynchronously(displayedProposals: displayedProposals, in: root)
        }
        return try await withTaskCancellationHandler(operation: {
            try await worker.value
        }, onCancel: {
            worker.cancel()
        })
    }

    private struct Candidate: Sendable {
        let proposal: Proposal
        let url: URL
    }

    private static func inspectSynchronously(displayedProposals: [Proposal], in root: URL) throws -> [DuplicateGroup] {
        // checkedFiles validates the root and restricts us to its visible,
        // top-level entries.  The additional fingerprint test rejects symlinks,
        // cloud placeholders, and proposals that have gone stale.
        let visible = Dictionary(uniqueKeysWithValues: try checkedFiles(in: root).map { ($0.lastPathComponent, $0) })
        var seen = Set<String>()
        var bySize: [Int64: [Candidate]] = [:]
        for proposal in displayedProposals {
            try Task.checkCancellation()
            guard seen.insert(proposal.original).inserted,
                  isValidFilename(proposal.original),
                  let url = visible[proposal.original],
                  fingerprint(url) == proposal.stamp else { continue }
            bySize[proposal.stamp.size, default: []].append(Candidate(proposal: proposal, url: url))
        }

        var result: [DuplicateGroup] = []
        for candidates in bySize.values where candidates.count > 1 {
            var byDigest: [Data: [Candidate]] = [:]
            for candidate in candidates {
                try Task.checkCancellation()
                guard let digest = try digest(of: candidate) else { continue }
                byDigest[digest, default: []].append(candidate)
            }

            for digestMatches in byDigest.values where digestMatches.count > 1 {
                var exactGroups: [[Candidate]] = []
                for candidate in digestMatches {
                    try Task.checkCancellation()
                    if let index = try exactGroups.firstIndex(where: { try identical(candidate, $0[0]) }) {
                        exactGroups[index].append(candidate)
                    } else {
                        exactGroups.append([candidate])
                    }
                }
                for group in exactGroups where group.count > 1 {
                    // A final stamp check prevents a file changed during the
                    // background read from being shown as a cleanup proposal.
                    guard group.allSatisfy({ fingerprint($0.url) == $0.proposal.stamp }) else { continue }
                    result.append(DuplicateGroup(files: group.map(\.proposal).sorted {
                        $0.original.localizedStandardCompare($1.original) == .orderedAscending
                    }))
                }
            }
        }
        return result.sorted {
            ($0.files.first?.original ?? "").localizedStandardCompare($1.files.first?.original ?? "") == .orderedAscending
        }
    }

    private static func digest(of candidate: Candidate) throws -> Data? {
        guard let handle = openVerified(candidate) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        guard fingerprint(candidate.url) == candidate.proposal.stamp else { return nil }
        return Data(hasher.finalize())
    }

    private static func identical(_ lhs: Candidate, _ rhs: Candidate) throws -> Bool {
        guard let left = openVerified(lhs), let right = openVerified(rhs) else { return false }
        defer { try? left.close(); try? right.close() }
        while true {
            try Task.checkCancellation()
            let leftChunk = try left.read(upToCount: 1 << 20) ?? Data()
            let rightChunk = try right.read(upToCount: 1 << 20) ?? Data()
            guard leftChunk == rightChunk else { return false }
            if leftChunk.isEmpty { break }
        }
        return fingerprint(lhs.url) == lhs.proposal.stamp && fingerprint(rhs.url) == rhs.proposal.stamp
    }

    private static func openVerified(_ candidate: Candidate) -> FileHandle? {
        let fd = open(candidate.url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0,
              info.st_mode & S_IFMT == S_IFREG,
              info.st_flags & UInt32(SF_DATALESS) == 0,
              Stamp(info) == candidate.proposal.stamp else {
            close(fd)
            return nil
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
}
