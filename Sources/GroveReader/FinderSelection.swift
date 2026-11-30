import Foundation
import GroveCore

extension Reader {
    /// Validate the entire Finder selection before replacing the active workspace.
    public static func folderForSelection(_ files: [URL]) throws -> URL {
        guard let folder = files.first?.deletingLastPathComponent(),
              files.allSatisfy({ $0.deletingLastPathComponent() == folder }) else {
            throw GroveError("Select files from one folder so Folio Grove can review them together.")
        }
        let visibleNames = Set(try checkedFiles(in: folder).map(\.lastPathComponent))
        guard files.allSatisfy({ visibleNames.contains($0.lastPathComponent) && Reader.eligibleStamp($0) != nil }) else {
            throw GroveError("Folio Grove can review only visible, locally available regular files.")
        }
        return folder
    }
}
