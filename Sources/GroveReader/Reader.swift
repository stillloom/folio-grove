import Foundation
import PDFKit
import Vision
import ImageIO
import GroveCore

public actor ScanSession {
    private var root: URL?
    private var engine: LocalModel?
    private var cache: [String: Proposal] = [:]
    public init() {}

    public func scan(_ folder: URL, model: LocalModel = .builtin) async throws -> [Proposal] {
        let previous = root == folder && engine == model ? cache : [:]
        let rows = try await Reader.scan(folder, model: model, previous: previous)
        root = folder
        engine = model
        cache = Dictionary(uniqueKeysWithValues: rows.map { ($0.original, $0) })
        return rows
    }
}

public enum Reader {
    public static func scan(_ root: URL, model: LocalModel = .builtin) async throws -> [Proposal] {
        try await scan(root, model: model, previous: [:])
    }

    fileprivate static func scan(_ root: URL, model: LocalModel, previous: [String: Proposal]) async throws -> [Proposal] {
        try checkFolder(root)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey], options: [.skipsHiddenFiles])
        return try await withThrowingTaskGroup(of: Proposal?.self) { group in
            var iterator = files.makeIterator()
            func enqueue(_ url: URL) {
                group.addTask {
                    try Task.checkCancellation()
                    guard !["part", "crdownload", "download", "icloud"].contains(url.pathExtension.lowercased()),
                          (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus != .notDownloaded,
                          let stamp = fingerprint(url) else { return nil }
                    if let cached = previous[url.lastPathComponent], cached.stamp == stamp { return cached }
                    let (proposal, text) = autoreleasepool { classify(url, stamp: stamp) }
                    let result = try await model.refine(proposal, text: text)
                    return fingerprint(url) == stamp ? result : nil
                }
            }
            for _ in 0..<3 { if let url = iterator.next() { enqueue(url) } }
            var rows: [Proposal] = []
            while let next = try await group.next() {
                if let next { rows.append(next) }
                if let url = iterator.next() { enqueue(url) }
            }
            return rows.sorted { $0.original.localizedStandardCompare($1.original) == .orderedAscending }
        }
    }

    static func ocr(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
    }

    static func classify(_ url: URL, stamp: Stamp) -> (Proposal, String) {
        let ext = url.pathExtension.lowercased()
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
        var text = ""
        var shelf: Shelf = .review
        switch ext {
        case "txt", "md", "csv":
            shelf = .notes
            if let handle = try? FileHandle(forReadingFrom: url) {
                defer { try? handle.close() }
                text = (try? handle.read(upToCount: 32768)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            }
        case "pdf":
            shelf = .documents
            if size < 32_000_000, let page = PDFDocument(url: url)?.page(at: 0) {
                text = page.string ?? ""
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let image = page.thumbnail(of: CGSize(width: 1400, height: 1800), for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil) { text = ocr(image) }
            }
        case "jpg","jpeg","png","heic","tiff","webp":
            shelf = .pictures
            if size < 32_000_000, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1800] as CFDictionary) { text = ocr(image) }
        case "wav","mp3","aiff","m4a","flac": shelf = .audio
        case "mov","mp4","mkv": shelf = .movies
        case "zip","gz","7z","tar": shelf = .archives
        case "docx","xlsx","pptx","pages","numbers","key": shelf = .documents
        default: break
        }
        let rules: [(Shelf, String)] = [(.finance, "invoice|receipt|amount due|bank statement"), (.travel, "boarding pass|flight number|itinerary|hotel reservation")]
        let matches: [(Shelf, String)] = rules.compactMap { category, pattern in
            text.range(of: "\\b(" + pattern + ")\\b", options: [.regularExpression, .caseInsensitive]).map { (category, String(text[$0])) }
        }
        let title = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { $0.count >= 4 }
        var reason = shelf == .review ? "Unrecognized file type. Choose a collection to file it." : "Filed by its ." + ext + " extension."
        if matches.count == 1, let (category, evidence) = matches.first {
            shelf = category
            reason = "Matched “" + evidence + "” in the file."
        } else if matches.count > 1 { shelf = .review; reason = "Contains both finance and travel terms. Choose a collection." }
        var name = url.lastPathComponent
        if let title {
            let cleaned = String(title.prefix(80)).components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .#"))
            if !cleaned.isEmpty && cleaned.utf8.count < 190 { name = cleaned + "." + url.pathExtension; reason += " Name from the first readable line." }
        }
        return (Proposal(original: url.lastPathComponent, name: name, shelf: shelf, reason: reason, stamp: stamp), String(text.prefix(3600)))
    }
}
