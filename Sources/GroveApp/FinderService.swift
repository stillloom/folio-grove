import AppKit
import GroveCore
import GroveReader

/// A Finder Services request is deliberately constrained to one direct folder.
/// Grove's review and undo records are folder-scoped, so accepting files from
/// multiple folders here would make a later move ambiguous.
struct FinderSelectionRequest {
    let id = UUID()
    let folder: URL
    let fileNames: Set<String>
}

@MainActor
final class FinderSelectionInbox: ObservableObject {
    @Published private(set) var request: FinderSelectionRequest?

    func receive(_ request: FinderSelectionRequest) {
        self.request = request
    }
}

@MainActor final class FinderService: NSObject {
    private let receive: @MainActor (FinderSelectionRequest) -> Void

    init(receive: @escaping @MainActor (FinderSelectionRequest) -> Void) {
        self.receive = receive
    }

    @objc(reviewSelectedFiles:userData:error:)
    func reviewSelectedFiles(_ pasteboard: NSPasteboard,
                             userData: String,
                             error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            let request = try selection(from: pasteboard)
            receive(request)
            NSApp.activate(ignoringOtherApps: true)
        } catch let serviceError {
            error.pointee = serviceError.localizedDescription as NSString
        }
    }

    private func selection(from pasteboard: NSPasteboard) throws -> FinderSelectionRequest {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              !urls.isEmpty else {
            throw GroveError("Select one or more local files in Finder.")
        }

        let files = urls.map(\.standardizedFileURL)
        let folder = try Reader.folderForSelection(files)
        return FinderSelectionRequest(folder: folder, fileNames: Set(files.map(\.lastPathComponent)))
    }
}
