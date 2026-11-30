import Foundation
import PDFKit
import Vision
import ImageIO
import GroveCore

public actor ScanSession {
    private var root: URL?
    private var cache: [String: ReaderCacheEntry] = [:]
    private var generation = 0
    public init() {}

    public func scan(_ folder: URL, fileNames: Set<String>? = nil, model: LocalModel = .builtin) async throws -> [Proposal] {
        generation += 1
        let scanGeneration = generation
        let entries = try await Reader.scan(folder, model: model, previous: root == folder ? cache : [:], fileNames: fileNames)
        try Task.checkCancellation()
        if scanGeneration == generation {
            root = folder
            cache = entries
        }
        return Reader.rows(from: entries)
    }

    /// Searches the text already extracted by the most recent scan. This never
    /// reads the folder or asks a local model to run again.
    public func matchingFileIDs(for query: String) -> Set<String> {
        Reader.matchingFileIDs(in: cache, query: query)
    }
}

struct ReaderCacheEntry: Sendable {
    let source: Proposal
    let text: String
    let searchTerms: Set<String>
    let model: LocalModel
    let proposal: Proposal

    init(source: Proposal, text: String, model: LocalModel, proposal: Proposal) {
        self.source = source
        self.text = text
        self.searchTerms = Reader.searchTerms(in: text)
        self.model = model
        self.proposal = proposal
    }
}

public enum Reader {
    private static let rules: [(Shelf, NSRegularExpression)] = [
        (.finance, try! NSRegularExpression(pattern: #"\b(invoice|receipt|amount due|bank statement)\b"#, options: .caseInsensitive)),
        (.travel, try! NSRegularExpression(pattern: #"\b(boarding pass|flight number|itinerary|hotel reservation)\b"#, options: .caseInsensitive))
    ]
    private static let financeHeading = try! NSRegularExpression(pattern: #"^(invoice|receipt|bank statement)\b"#, options: .caseInsensitive)
    private static let financeDetail = try! NSRegularExpression(pattern: #"(?im)^\s*(?:total|amount due|balance)\s*[: ]\s*[$€£₹]?\s*\d"#)
    private static let travelHeading = try! NSRegularExpression(pattern: #"^(boarding pass|hotel reservation|flight itinerary)\b"#, options: .caseInsensitive)
    private static let travelDetail = try! NSRegularExpression(pattern: #"(?im)^\s*(?:flight|booking|confirmation|reservation)\s*(?:number|code|ref|#|:)\s*[: ]?\s*[A-Z0-9-]{3,}\b"#)

    public static func scan(_ root: URL, model: LocalModel = .builtin) async throws -> [Proposal] {
        rows(from: try await scan(root, model: model, previous: [:]))
    }

    static func scan(_ root: URL, model: LocalModel, previous: [String: ReaderCacheEntry], fileNames: Set<String>? = nil) async throws -> [String: ReaderCacheEntry] {
        let files = try checkedFiles(in: root).filter { fileNames?.contains($0.lastPathComponent) ?? true }
        var entries: [String: ReaderCacheEntry] = [:]
        typealias File = (url: URL, stamp: Stamp, cached: ReaderCacheEntry?)
        var pending: [File] = []
        for url in files {
            try Task.checkCancellation()
            guard let stamp = eligibleStamp(url) else { continue }
            let cached = previous[url.lastPathComponent].flatMap { $0.source.stamp == stamp ? $0 : nil }
            if let cached, cached.model == model {
                entries[url.lastPathComponent] = cached
                continue
            }
            pending.append((url, stamp, cached))
        }

        return try await withThrowingTaskGroup(of: (String, ReaderCacheEntry)?.self) { group in
            var iterator = pending.makeIterator()
            func enqueue(_ work: File) {
                group.addTask {
                    try Task.checkCancellation()
                    let source: Proposal
                    let text: String
                    if let cached = work.cached {
                        source = cached.source
                        text = cached.text
                    } else {
                        (source, text) = autoreleasepool { classify(work.url, stamp: work.stamp) }
                    }
                    let result = try await model.refine(source, text: text)
                    guard fingerprint(work.url) == work.stamp else { return nil }
                    return (work.url.lastPathComponent, ReaderCacheEntry(source: source, text: text, model: model, proposal: result))
                }
            }
            for _ in 0..<3 { if let work = iterator.next() { enqueue(work) } }
            while let next = try await group.next() {
                if let next { entries[next.0] = next.1 }
                if let work = iterator.next() { enqueue(work) }
            }
            return entries
        }
    }

    static func rows(from entries: [String: ReaderCacheEntry]) -> [Proposal] {
        entries.values.map(\.proposal)
            .sorted { $0.original.localizedStandardCompare($1.original) == .orderedAscending }
    }

    /// Returns files containing every meaningful word in a natural-language
    /// query. Filler words such as "to" and "my" do not make a local content
    /// search miss an otherwise relevant document.
    static func matchingFileIDs(in entries: [String: ReaderCacheEntry], query: String) -> Set<String> {
        let terms = searchTerms(in: query)
        guard !terms.isEmpty else { return Set(entries.keys) }
        return Set(entries.compactMap { name, entry in
            terms.isSubset(of: entry.searchTerms) ? name : nil
        })
    }

    static func searchTerms(in text: String) -> Set<String> {
        let ignored: Set<String> = [
            "a", "an", "and", "are", "at", "find", "for", "from", "get", "i", "in", "is", "it",
            "locate", "my", "of", "on", "or", "please", "show", "the", "this", "to", "with", "you"
        ]
        return Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count > 1 && !ignored.contains($0) })
    }

    static func ocr(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    }

    /// The files that may safely be read or offered for filing.  Keep this at
    /// the reader boundary so folder watching and scanning agree about what an
    /// arrival is.
    static func eligibleStamp(_ url: URL) -> Stamp? {
        guard !url.lastPathComponent.hasPrefix("."),
              !["part", "crdownload", "download", "icloud"].contains(url.pathExtension.lowercased()),
              (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus != .notDownloaded,
              let stamp = fingerprint(url) else { return nil }
        return stamp
    }

    static func classify(_ url: URL, stamp: Stamp) -> (Proposal, String) {
        let ext = url.pathExtension.lowercased()
        var text = ""
        var sceneName: String?
        var coversWholeFile = false
        var shelf: Shelf = .review
        switch ext {
        case "txt", "md", "csv":
            shelf = .notes
            coversWholeFile = stamp.size <= 32768
            if let handle = try? FileHandle(forReadingFrom: url) {
                defer { try? handle.close() }
                text = (try? handle.read(upToCount: 32768)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            }
        case "pdf":
            shelf = .documents
            if stamp.size < 32_000_000, let document = PDFDocument(url: url), let page = document.page(at: 0) {
                coversWholeFile = document.pageCount == 1
                text = page.string ?? ""
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let image = page.thumbnail(of: CGSize(width: 1400, height: 1800), for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil) { text = ocr(image) }
            }
        case "jpg","jpeg","png","heic","tiff","webp":
            shelf = .pictures
            if stamp.size < 32_000_000, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary) {
                coversWholeFile = CGImageSourceGetCount(source) == 1
                text = ocr(image)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    sceneName = PhotoScene.suggestion(for: image)
                }
            }
        case "wav","mp3","aiff","m4a","flac": shelf = .audio
        case "mov","mp4","mkv": shelf = .movies
        case "zip","gz","7z","tar": shelf = .archives
        case "docx","xlsx","pptx","pages","numbers","key": shelf = .documents
        default: break
        }
        let textRange = NSRange(text.startIndex..., in: text)
        let matches: [(Shelf, String)] = rules.compactMap { category, pattern in
            pattern.firstMatch(in: text, range: textRange).flatMap { match in
                Range(match.range, in: text).map { (category, String(text[$0])) }
            }
        }
        let title = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { $0.count >= 4 }
        var reason = shelf == .review ? "Unrecognized file type. Choose a collection to file it." : "Suggested " + shelf.rawValue + " from the ." + ext + " extension."
        if matches.count == 1, let (category, evidence) = matches.first {
            shelf = category
            reason = "Matched “" + evidence + "” in the file."
        } else if matches.count > 1 { shelf = .review; reason = "Contains both finance and travel terms. Choose a collection." }
        var name = url.lastPathComponent
        if let title {
            let cleaned = String(title.prefix(80)).components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .#"))
            if !cleaned.isEmpty && cleaned.utf8.count < 190 { name = cleaned + "." + url.pathExtension; reason += " Name from the first readable line." }
        } else if let sceneName {
            name = sceneName + "." + url.pathExtension
            reason += " Name from a confident on-device scene label."
        }
        let confident = coversWholeFile && matches.count == 1 && clearlyLabeled(title: title ?? "", text: text, shelf: shelf)
        return (Proposal(original: url.lastPathComponent, name: name, shelf: shelf, reason: reason, stamp: stamp, isAutoFileCandidate: confident), String(text.prefix(3600)))
    }

    private static func clearlyLabeled(title: String, text: String, shelf: Shelf) -> Bool {
        let heading: NSRegularExpression
        let detail: NSRegularExpression
        switch shelf {
        case .finance:
            heading = financeHeading
            detail = financeDetail
        case .travel:
            heading = travelHeading
            detail = travelDetail
        default: return false
        }
        return heading.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) != nil
            && detail.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
