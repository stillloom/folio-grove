import AppKit
import CoreGraphics
import CoreText
import Darwin
import Foundation
import XCTest
@testable import GroveCore
@testable import GroveReader

final class GroveTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        for root in roots { try? FileManager.default.removeItem(at: root) }
        roots.removeAll()
        super.tearDown()
    }

    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FolioGroveTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        return root
    }

    private func file(_ name: String, contents: String, in root: URL) throws {
        let url = root.appendingPathComponent(name)
        try contents.data(using: .utf8)!.write(to: url)
    }

    private func proposal(_ name: String, as renamed: String, shelf: Shelf, in root: URL) throws -> Proposal {
        let url = root.appendingPathComponent(name)
        return Proposal(original: name, name: renamed, shelf: shelf, reason: "test", stamp: try XCTUnwrap(fingerprint(url)))
    }

    func testAutoFilingRequiresAHeadingAndCorroboratingDetails() async throws {
        let root = try folder()
        try file("invoice.txt", contents: "Invoice #107\nAmount due $45.00", in: root)
        try file("ticket.txt", contents: "Boarding pass\nFlight number AA161", in: root)
        try file("mixed.txt", contents: "Invoice #109\nAmount due $45.00\nHotel reservation", in: root)
        try file("note.txt", contents: "Remember the invoice\nAmount due $45.00", in: root)
        try file("excerpt.txt", contents: "Invoice #111\nAmount due $45\n" + String(repeating: " ", count: 33000) + "Hotel reservation", in: root)
        try file("heading.txt", contents: "Receipt template", in: root)
        let rows = try await Reader.scan(root)
        XCTAssertEqual(Set(rows.filter(\.isAutoFileCandidate).map(\.original)), ["invoice.txt", "ticket.txt"])
        var edited = try XCTUnwrap(rows.first(where: \.isAutoFileCandidate))
        edited.name = "My edited filename.txt"
        XCTAssertFalse(edited.isAutoFileCandidate)
        let replay = try JSONDecoder().decode([Proposal].self, from: JSONEncoder().encode(rows))
        XCTAssertTrue(replay.allSatisfy { !$0.isAutoFileCandidate })
    }

    func testAutomaticBatchIsLocalToItsFolderAndCanBeUndone() async throws {
        let root = try folder()
        let other = try folder()
        let first = root.appendingPathComponent("download.txt")
        try file("download.txt", contents: "Invoice #012\nAmount due $55", in: root)
        let original = try Data(contentsOf: first)
        try file("draft.md", contents: "Work in progress", in: root)
        let scanned = try await Reader.scan(root)
        XCTAssertThrowsError(try Library.apply(scanned, in: root, automatically: true))
        XCTAssertTrue(try Library.history(root).isEmpty)
        try Library.apply(scanned.filter(\.isAutoFileCandidate), in: root, automatically: true)
        let batch = try XCTUnwrap(Library.history(root).first)
        XCTAssertTrue(batch.wasAutomatic)
        XCTAssertEqual(batch.files.map(\.original), ["download.txt"])
        XCTAssertTrue(try Library.history(other).isEmpty)
        try Library.undo(root, batch: batch.id)
        XCTAssertEqual(try Data(contentsOf: first), original)
        XCTAssertTrue(try Library.history(root).isEmpty)
    }

    func testApplyRejectsDestinationCollisionWithoutReplacingEitherFile() throws {
        let root = try folder()
        try file("source.txt", contents: "source", in: root)
        let finance = root.appendingPathComponent(Shelf.finance.rawValue)
        try FileManager.default.createDirectory(at: finance, withIntermediateDirectories: true)
        try file("target.txt", contents: "existing", in: finance)

        XCTAssertThrowsError(try Library.apply([try proposal("source.txt", as: "target.txt", shelf: .finance, in: root)], in: root)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Finance/target.txt"))
            XCTAssertTrue(error.localizedDescription.contains("Change the proposed filename"))
        }
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("source.txt")), "source")
        XCTAssertEqual(try String(contentsOf: finance.appendingPathComponent("target.txt")), "existing")
        XCTAssertTrue(try Library.history(root).isEmpty)
    }

    func testApplyRejectsPlanWithDuplicateDestinationBeforeMovingAnything() throws {
        let root = try folder()
        try file("first.txt", contents: "first", in: root)
        try file("second.txt", contents: "second", in: root)
        let first = try proposal("first.txt", as: "kept.txt", shelf: .notes, in: root)
        let second = try proposal("second.txt", as: "kept.txt", shelf: .notes, in: root)

        XCTAssertThrowsError(try Library.apply([first, second], in: root))

        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("first.txt")), "first")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("second.txt")), "second")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(Shelf.notes.rawValue).path))
        XCTAssertTrue(try Library.history(root).isEmpty)
    }

    func testApplyRejectsPlanWithDuplicateSourceBeforeMovingAnything() throws {
        let root = try folder()
        try file("source.txt", contents: "source", in: root)
        let first = try proposal("source.txt", as: "first.txt", shelf: .notes, in: root)
        let second = try proposal("source.txt", as: "second.txt", shelf: .notes, in: root)

        XCTAssertThrowsError(try Library.apply([first, second], in: root))

        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("source.txt")), "source")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(Shelf.notes.rawValue).path))
        XCTAssertTrue(try Library.history(root).isEmpty)
    }

    func testApplyRejectsStaleFileAndDoesNotCreateHistory() throws {
        let root = try folder()
        try file("note.txt", contents: "first", in: root)
        let plan = try proposal("note.txt", as: "renamed.txt", shelf: .notes, in: root)
        try file("note.txt", contents: "changed after scan", in: root)

        XCTAssertThrowsError(try Library.apply([plan], in: root))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("note.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(Shelf.notes.rawValue).appendingPathComponent("renamed.txt").path))
        XCTAssertTrue(try Library.history(root).isEmpty)
    }

    func testUndoConflictLeavesMovedFileAndJournalForRetry() throws {
        let root = try folder()
        try file("note.txt", contents: "original", in: root)
        let plan = try proposal("note.txt", as: "kept.txt", shelf: .notes, in: root)
        try file("other.txt", contents: "another file", in: root)
        let unaffected = try proposal("other.txt", as: "other-kept.txt", shelf: .notes, in: root)
        try Library.apply([unaffected, plan], in: root)
        try file("note.txt", contents: "new destination", in: root)

        XCTAssertThrowsError(try Library.undo(root)) { error in
            XCTAssertTrue(error.localizedDescription.contains("1 restored"))
            XCTAssertTrue(error.localizedDescription.contains("retry Undo batch"))
        }
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("note.txt")), "new destination")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(Shelf.notes.rawValue).appendingPathComponent("kept.txt")), "original")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("other.txt")), "another file")
        XCTAssertEqual(try XCTUnwrap(Library.history(root).first).files.map(\.original), ["note.txt"])
    }

    func testPartialBatchRecordsOnlyFilesThatActuallyMoved() throws {
        let root = try folder()
        try file("first.txt", contents: "one", in: root)
        try file("second.txt", contents: "two", in: root)
        let first = try proposal("first.txt", as: "first-kept.txt", shelf: .notes, in: root)
        let second = try proposal("second.txt", as: "second-kept.txt", shelf: .notes, in: root)
        try file("second.txt", contents: "stale", in: root)

        XCTAssertThrowsError(try Library.apply([first, second], in: root)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Filed 1 of 2"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("first.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(Shelf.notes.rawValue).appendingPathComponent("first-kept.txt").path))
        XCTAssertEqual(try XCTUnwrap(Library.history(root).first).files.map(\.original), ["first.txt"])
        try Library.undo(root)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("first.txt").path))
    }

    func testUndoingOneFileKeepsTheRestOfItsBatchInHistory() throws {
        let root = try folder()
        try file("first.txt", contents: "one", in: root)
        try file("second.txt", contents: "two", in: root)
        let first = try proposal("first.txt", as: "first-kept.txt", shelf: .notes, in: root)
        let second = try proposal("second.txt", as: "second-kept.txt", shelf: .finance, in: root)

        try Library.apply([first, second], in: root)
        let batch = try XCTUnwrap(Library.history(root).first)

        try Library.undo(root, batch: batch.id, file: first.original)

        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("first.txt")), "one")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(Shelf.finance.rawValue).appendingPathComponent("second-kept.txt").path))
        XCTAssertEqual(try XCTUnwrap(Library.history(root).first).files.map(\.original), [second.original])
    }

    func testUndoingOneFileLeavesHistoryUntouchedWhenItsOriginalNameConflicts() throws {
        let root = try folder()
        try file("note.txt", contents: "original", in: root)
        let note = try proposal("note.txt", as: "kept.txt", shelf: .notes, in: root)
        try Library.apply([note], in: root)
        let batch = try XCTUnwrap(Library.history(root).first)
        try file("note.txt", contents: "new destination", in: root)

        XCTAssertThrowsError(try Library.undo(root, batch: batch.id, file: note.original)) { error in
            XCTAssertTrue(error.localizedDescription.contains("retry Undo batch"))
        }

        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("note.txt")), "new destination")
        XCTAssertEqual(try XCTUnwrap(Library.history(root).first).files.map(\.original), [note.original])
    }

    func testUndoRecoversAnIntentRecordedBeforeItsCollectionExists() throws {
        let root = try folder()
        try file("interrupted.txt", contents: "still at root", in: root)
        let intent = try proposal("interrupted.txt", as: "interrupted.txt", shelf: .notes, in: root)
        let journal = root.appendingPathComponent(".foliogrove-history.json")
        try JSONEncoder().encode([Batch(id: UUID(), date: Date(), files: [intent])]).write(to: journal)

        try Library.undo(root)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("interrupted.txt")), "still at root")
        XCTAssertTrue(try Library.history(root).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(Shelf.notes.rawValue).path))
    }

    func testJournalRejectsNamedPipeWithoutBlocking() throws {
        let root = try folder()
        let journal = root.appendingPathComponent(".foliogrove-history.json")
        XCTAssertEqual(mkfifo(journal.path, 0o600), 0)

        XCTAssertThrowsError(try Library.history(root))
    }

    func testJournalDoesNotFollowSymlink() throws {
        let root = try folder()
        let outside = try folder().appendingPathComponent("history.json")
        let recorded = [Batch(id: UUID(), date: Date(), files: [])]
        try JSONEncoder().encode(recorded).write(to: outside)
        let journal = root.appendingPathComponent(".foliogrove-history.json")
        try FileManager.default.createSymbolicLink(at: journal, withDestinationURL: outside)

        XCTAssertThrowsError(try Library.history(root))
        XCTAssertEqual(try JSONDecoder().decode([Batch].self, from: Data(contentsOf: outside)).map(\.id), recorded.map(\.id))
    }

    func testHistoryReadsJournalWithoutTheLooseFilesGate() throws {
        let root = try folder()
        try file("Package.swift", contents: "// package marker", in: root)

        XCTAssertTrue(try Library.history(root).isEmpty)
    }

    func testJournalIsReplacedByPrivateAtomicFile() throws {
        let root = try folder()
        try file("note.txt", contents: "original", in: root)
        let plan = try proposal("note.txt", as: "kept.txt", shelf: .notes, in: root)

        try Library.apply([plan], in: root)

        let journal = root.appendingPathComponent(".foliogrove-history.json")
        var info = stat()
        XCTAssertEqual(lstat(journal.path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o600)
        XCTAssertEqual(try JSONDecoder().decode([Batch].self, from: Data(contentsOf: journal)).count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.contains(".foliogrove-history-") }, [])
    }

    func testJournalWriteStaysWithLockedRootAfterPathIsReplaced() throws {
        let root = try folder()
        let moved = root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-moved")
        roots.append(moved)
        let recorded = [Batch(id: UUID(), date: Date(), files: [])]

        try Library.locked(root) { fd, _ in
            try FileManager.default.moveItem(at: root, to: moved)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            try Library.save(recorded, in: fd)
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(".foliogrove-history.json").path))
        let journal = moved.appendingPathComponent(".foliogrove-history.json")
        XCTAssertEqual(try JSONDecoder().decode([Batch].self, from: Data(contentsOf: journal)).map(\.id), recorded.map(\.id))
    }

    func testFinderSelectionRejectsWholeRequestWhenOneFileIsIneligible() throws {
        let root = try folder()
        let good = root.appendingPathComponent("receipt.txt")
        try file("receipt.txt", contents: "Receipt", in: root)
        XCTAssertEqual(try Reader.folderForSelection([good]).path, root.path)
        for name in [".hidden", "receipt.PART", "pending.crdownload", "cloud.icloud"] {
            try file(name, contents: "Incomplete", in: root)
            XCTAssertThrowsError(try Reader.folderForSelection([good, root.appendingPathComponent(name)]))
        }
    }

    func testScanExcludesSymlinksAndRejectsProjectFolders() async throws {
        let root = try folder()
        try file("visible.txt", contents: "plain note", in: root)
        let outsideRoot = try folder()
        let outside = outsideRoot.appendingPathComponent("outside.txt")
        try "outside".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked.txt"), withDestinationURL: outside)

        let results = try await Reader.scan(root)
        XCTAssertEqual(results.map(\.original), ["visible.txt"])

        let project = try folder()
        try file("Package.swift", contents: "// package marker", in: project)
        XCTAssertThrowsError(try checkFolder(project))
        do {
            _ = try await Reader.scan(project)
            XCTFail("Expected project folder scan to fail")
        } catch {}
    }

    func testTextAndPdfContentClassification() async throws {
        let root = try folder()
        try file("receipt.txt", contents: "Garden receipt\nAmount due $42", in: root)
        let pdf = root.appendingPathComponent("flight.pdf")
        try writePDF("Flight itinerary\nFlight number FG42", to: pdf)

        let results = try await Reader.scan(root)
        XCTAssertEqual(results.first(where: { $0.original == "receipt.txt" })?.shelf, .finance)
        XCTAssertEqual(results.first(where: { $0.original == "flight.pdf" })?.shelf, .travel)
    }

    func testScanSessionLimitsFinderReviewToSelectedNames() async throws {
        let root = try folder()
        try file("selected.txt", contents: "Garden receipt\nAmount due $42", in: root)
        try file("not-selected.txt", contents: "Flight itinerary\nFlight number FG42", in: root)

        let results = try await ScanSession().scan(root, fileNames: ["selected.txt"])

        XCTAssertEqual(results.map(\.original), ["selected.txt"])
    }

    func testOCRReadsRenderedReceiptText() throws {
        let size = NSSize(width: 1600, height: 500)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 96), .foregroundColor: NSColor.black]
        NSAttributedString(string: "Invoice 2048", attributes: style).draw(at: NSPoint(x: 80, y: 180))
        image.unlockFocus()
        let text = Reader.ocr(try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))).lowercased()
        XCTAssertTrue(text.contains("invoice"), "Expected Vision OCR to read rendered invoice text, got: \(text)")
    }

    func testPhotoSceneNamesOnlyClearAndUnambiguousLabels() {
        XCTAssertEqual(PhotoScene.suggestion(from: [.init(identifier: "beach", confidence: 0.96)]), "Beach photo")
        XCTAssertEqual(PhotoScene.suggestion(from: [.init(identifier: "animal/dog", confidence: 0.94)]), "Dog photo")
        XCTAssertNil(PhotoScene.suggestion(from: [.init(identifier: "beach", confidence: 0.87)]))
        XCTAssertNil(PhotoScene.suggestion(from: [
            .init(identifier: "beach", confidence: 0.95),
            .init(identifier: "ocean", confidence: 0.89)
        ]))
        XCTAssertNil(PhotoScene.suggestion(from: [.init(identifier: "unfamiliar-object", confidence: 0.99)]))
        XCTAssertNil(PhotoScene.suggestion(from: [
            .init(identifier: "unfamiliar-object", confidence: 0.99),
            .init(identifier: "beach", confidence: 0.96)
        ]))
    }

    func testPhotoSceneSuggestionNeverMakesAnImageAutoFileCandidate() throws {
        let root = try folder()
        let image = NSImage(size: NSSize(width: 24, height: 24))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 24, height: 24)).fill()
        image.unlockFocus()
        let data = try XCTUnwrap(image.tiffRepresentation)
        try data.write(to: root.appendingPathComponent("camera.tiff"))

        let result = Reader.classify(root.appendingPathComponent("camera.tiff"), stamp: try XCTUnwrap(fingerprint(root.appendingPathComponent("camera.tiff"))))
        XCTAssertEqual(result.0.shelf, .pictures)
        XCTAssertFalse(result.0.isAutoFileCandidate)
    }

    func testReaderCacheKeepsLocalExtractionOnlyForUnchangedFiles() async throws {
        let root = try folder()
        try file("receipt.txt", contents: "Invoice #107\nAmount due $45.00", in: root)

        let cold = try await Reader.scan(root, model: .builtin, previous: [:])
        let coldEntry = try XCTUnwrap(cold["receipt.txt"])
        XCTAssertTrue(coldEntry.text.contains("Amount due"))

        let warm = try await Reader.scan(root, model: .builtin, previous: cold)
        let warmEntry = try XCTUnwrap(warm["receipt.txt"])
        XCTAssertEqual(warmEntry.source.stamp, coldEntry.source.stamp)
        XCTAssertEqual(warmEntry.text, coldEntry.text)
        XCTAssertEqual(warmEntry.proposal.name, coldEntry.proposal.name)
        XCTAssertEqual(warmEntry.proposal.shelf, coldEntry.proposal.shelf)

        // Give the two stages distinct names so rerunning extraction and blindly
        // returning the previous engine decision would both fail this check.
        var extracted = coldEntry.source
        extracted.name = "local-extraction.txt"
        var refined = extracted
        refined.name = "model-suggestion.txt"
        let otherEngine = ReaderCacheEntry(source: extracted, text: coldEntry.text, model: .ollama, proposal: refined)
        let switched = try await Reader.scan(root, model: .builtin, previous: ["receipt.txt": otherEngine])
        XCTAssertEqual(switched["receipt.txt"]?.proposal.name, extracted.name)

        try file("receipt.txt", contents: "Boarding pass\nFlight number FG42\nchanged", in: root)
        let changed = try await Reader.scan(root, model: .builtin, previous: warm)
        let changedEntry = try XCTUnwrap(changed["receipt.txt"])
        XCTAssertNotEqual(changedEntry.source.stamp, warmEntry.source.stamp)
        XCTAssertTrue(changedEntry.text.contains("Boarding pass"))

        try FileManager.default.removeItem(at: root.appendingPathComponent("receipt.txt"))
        let deleted = try await Reader.scan(root, model: .builtin, previous: changed)
        XCTAssertTrue(deleted.isEmpty)
    }

    func testSearchUsesCachedExtractedTextForNaturalLanguageQueries() async throws {
        let root = try folder()
        try file("boarding-pass.txt", contents: "Flight itinerary\nFlight number FG42\nDestination: Tokyo", in: root)
        try file("garden-notes.txt", contents: "Buy more compost for the tomatoes", in: root)

        let session = ScanSession()
        _ = try await session.scan(root)

        let flightMatches = await session.matchingFileIDs(for: "find my flight to Tokyo")
        let compostMatches = await session.matchingFileIDs(for: "compost")
        XCTAssertEqual(flightMatches, ["boarding-pass.txt"])
        XCTAssertEqual(compostMatches, ["garden-notes.txt"])
    }

    func testKevScanSessionColdWarmCacheAndInvalidation() async throws {
        guard ProcessInfo.processInfo.environment["GROVE_TEST_KEV"] == "1" else {
            throw XCTSkip("Set GROVE_TEST_KEV=1 to exercise the local Kev model.")
        }
        let root = try Sample.create()
        roots.append(root)
        let clock = ContinuousClock()

        var firstColdPlan: Data?
        for trial in 1...3 {
            let session = ScanSession()
            let coldStart = clock.now
            let cold = try await session.scan(root, model: .kev)
            let coldElapsed = coldStart.duration(to: clock.now)
            let warmStart = clock.now
            let warm = try await session.scan(root, model: .kev)
            let warmElapsed = warmStart.duration(to: clock.now)
            print("Kev ScanSession trial \(trial): cold \(milliseconds(coldElapsed)) ms, warm \(milliseconds(warmElapsed)) ms")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let coldPlan = try encoder.encode(cold)
            XCTAssertEqual(try encoder.encode(warm), coldPlan, "Warm scan must return exactly the cold result.")
            if let firstColdPlan {
                XCTAssertEqual(coldPlan, firstColdPlan, "Fresh sessions must give the same Kev decisions and displayed scores.")
            } else {
                firstColdPlan = coldPlan
            }
        }

        let session = ScanSession()
        let beforeRows = try await session.scan(root, model: .kev)
        let before = try XCTUnwrap(beforeRows.first { $0.original == "download-2048.txt" })
        try "\nUpdated after cache warmup".appendLine(to: root.appendingPathComponent("download-2048.txt"))
        let changedRows = try await session.scan(root, model: .kev)
        let changed = try XCTUnwrap(changedRows.first { $0.original == "download-2048.txt" })
        XCTAssertNotEqual(changed.stamp, before.stamp, "Changed file must not reuse the cached proposal.")
    }

    func testSampleCreatesFreshFictionalFolderWithRecognizedAndReviewableFiles() async throws {
        let first = try Sample.create()
        let second = try Sample.create()
        roots += [first, second]

        XCTAssertNotEqual(first, second)
        XCTAssertTrue(first.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertEqual(
            Set(try FileManager.default.contentsOfDirectory(atPath: first.path)),
            Set(["download-2048.txt", "hotel-confirmation.txt", "garden-notes.md", "bookshop-receipt.txt", "weekend-itinerary.txt", "travel-expense-question.txt"])
        )

        let proposals = try await Reader.scan(first)
        XCTAssertEqual(proposals.count, 6)
        XCTAssertEqual(proposals.first(where: { $0.original == "download-2048.txt" })?.shelf, .finance)
        XCTAssertEqual(proposals.first(where: { $0.original == "hotel-confirmation.txt" })?.shelf, .travel)
        XCTAssertEqual(proposals.first(where: { $0.original == "garden-notes.md" })?.shelf, .notes)
        XCTAssertEqual(proposals.first(where: { $0.original == "travel-expense-question.txt" })?.shelf, .review)
    }

    private func writePDF(_ text: String, to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw XCTSkip("Cannot create PDF context") }
        context.beginPDFPage(nil)
        let framesetter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 24)]))
        let path = CGMutablePath()
        path.addRect(CGRect(x: 54, y: 54, width: 504, height: 684))
        CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: text.utf16.count), path, nil), context)
        context.endPDFPage()
        context.closePDF()
    }

    private func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1_000 + Double(components.attoseconds) / 1e15
    }
}

private extension String {
    func appendLine(to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(utf8))
    }
}
