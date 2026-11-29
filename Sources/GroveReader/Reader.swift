import Foundation
import PDFKit
import Vision
import ImageIO
import GroveCore

public enum Reader {
    public static func scan(_ root: URL, model: LocalModel = .builtin) async throws -> [Proposal] {
        try checkFolder(root)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.ubiquitousItemDownloadingStatusKey], options: [.skipsHiddenFiles])
        var results: [Proposal] = []
        for url in files.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            try Task.checkCancellation()
            let item: (Proposal, String)? = autoreleasepool {
                guard !["part", "crdownload", "download", "icloud"].contains(url.pathExtension.lowercased()),
                      (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus != .notDownloaded,
                      let stamp = fingerprint(url) else { return nil }
                let proposal = classify(url, stamp: stamp)
                return fingerprint(url) == stamp ? proposal : nil
            }
            if let (proposal, text) = item {
                results.append(try await model.refine(proposal, text: text))
            }
        }
        return results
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
        let matches = rules.filter { text.range(of: "\\b(" + $0.1 + ")\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        let title = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { $0.count >= 4 }
        var reason = shelf == .review ? "Unrecognized file type. Choose a collection to file it." : "Filed by its ." + ext + " extension."
        if matches.count == 1, let match = matches.first {
            shelf = match.0
            reason = "Matched “" + String(text[text.range(of: "\\b(" + match.1 + ")\\b", options: [.regularExpression, .caseInsensitive])!]) + "” in the file."
        } else if matches.count > 1 { shelf = .review; reason = "Contains both finance and travel terms. Choose a collection." }
        var name = url.lastPathComponent
        if let title {
            let cleaned = String(title.prefix(80)).components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " .#"))
            if !cleaned.isEmpty && cleaned.utf8.count < 190 { name = cleaned + "." + url.pathExtension; reason += " Name from the first readable line." }
        }
        return (Proposal(original: url.lastPathComponent, name: name, shelf: shelf, reason: reason, stamp: stamp), String(text.prefix(3600)))
    }
}
