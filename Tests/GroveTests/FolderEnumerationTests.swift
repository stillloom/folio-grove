import Foundation
import XCTest
@testable import GroveCore

final class FolderEnumerationTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        for root in roots { try? FileManager.default.removeItem(at: root) }
        roots.removeAll()
        super.tearDown()
    }

    func testCheckedFilesExcludesHiddenEntriesBeforeReaderEligibility() throws {
        let root = try folder()
        let visible = root.appendingPathComponent("visible.txt")
        try write("visible", to: visible)
        try write("hidden", to: root.appendingPathComponent(".hidden.txt"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("folder"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked.txt"), withDestinationURL: visible)

        XCTAssertEqual(
            Set(try checkedFiles(in: root).map(\.lastPathComponent)),
            Set(["visible.txt", "folder", "linked.txt"])
        )
    }

    func testCheckedFilesExcludesFinderHiddenEntries() throws {
        let root = try folder()
        var hidden = root.appendingPathComponent("invisible.txt")
        try write("hidden", to: hidden)
        var values = URLResourceValues()
        values.isHidden = true
        try hidden.setResourceValues(values)

        XCTAssertFalse(try checkedFiles(in: root).contains(hidden))
    }

    func testCheckedFilesRejectsSymlinkAndProjectFolders() throws {
        let target = try folder()
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("FolderEnumerationLink-" + UUID().uuidString)
        roots.append(link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try checkedFiles(in: link))

        let project = try folder()
        try write("gitdir: elsewhere", to: project.appendingPathComponent(".git"))
        XCTAssertThrowsError(try checkedFiles(in: project))
    }

    func testFilenameValidatorChecksWholeFilename() {
        XCTAssertTrue(isValidFilename("report.txt"))
        XCTAssertFalse(isValidFilename(".hidden"))
        XCTAssertFalse(isValidFilename("nested/report.txt"))
        XCTAssertFalse(isValidFilename(String(repeating: "a", count: 256)))
    }

    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FolderEnumerationTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        return root
    }

    private func write(_ contents: String, to url: URL) throws {
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }
}
