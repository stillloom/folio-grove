import Foundation
import XCTest
@testable import GroveCore
@testable import GroveReader

final class FolderWatchTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        for root in roots { try? FileManager.default.removeItem(at: root) }
        roots.removeAll()
        super.tearDown()
    }

    func testGrowingArrivalWaitsForAnUnchangedPoll() throws {
        let root = try folder()
        var watch = try FolderWatch(folder: root)
        let draft = root.appendingPathComponent("draft.txt")

        try write("first", to: draft)
        XCTAssertNil(try watch.poll())
        try write("first, still downloading", to: draft)
        XCTAssertNil(try watch.poll())

        let changes = try XCTUnwrap(watch.poll())
        XCTAssertEqual(changes.stable.keys.sorted(), ["draft.txt"])
        XCTAssertEqual(changes.stable["draft.txt"], fingerprint(draft))
    }

    func testMultipleArrivalsAreBatchedAndReaderExclusionsAreIgnored() throws {
        let root = try folder()
        var watch = try FolderWatch(folder: root)
        try write("a", to: root.appendingPathComponent("a.txt"))
        try write("b", to: root.appendingPathComponent("b.pdf"))
        try write("hidden", to: root.appendingPathComponent(".hidden.txt"))
        try write("partial", to: root.appendingPathComponent("incoming.crdownload"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked.txt"), withDestinationURL: root.appendingPathComponent("a.txt"))

        XCTAssertNil(try watch.poll())
        XCTAssertEqual(try XCTUnwrap(watch.poll()).stable.keys.sorted(), ["a.txt", "b.pdf"])
    }

    func testBaselineFilesNeverBecomeAutomaticCandidatesButTheirStableEditRefreshes() throws {
        let root = try folder()
        let original = root.appendingPathComponent("already-here.txt")
        try write("before", to: original)
        var watch = try FolderWatch(folder: root)

        try write("after, modified after watch start", to: original)
        XCTAssertNil(try watch.poll())
        XCTAssertEqual(try XCTUnwrap(watch.poll()).stable, [:])
    }

    func testRemovalAndRestartAllowAnArrivalToBeConsideredAgain() throws {
        let root = try folder()
        var watch = try FolderWatch(folder: root)
        let url = root.appendingPathComponent("cancelled.txt")

        try write("partial", to: url)
        XCTAssertNil(try watch.poll())
        try FileManager.default.removeItem(at: url)
        XCTAssertEqual(try XCTUnwrap(watch.poll()).stable, [:])

        try write("restarted and complete", to: url)
        XCTAssertNil(try watch.poll())
        XCTAssertEqual(try XCTUnwrap(watch.poll()).stable.keys.sorted(), ["cancelled.txt"])
    }

    func testRestartLeavesPendingAndRestoredFilesForReview() throws {
        let root = try folder()
        let url = root.appendingPathComponent("receipt.txt")
        var watch = try FolderWatch(folder: root)
        try write("receipt in progress", to: url)
        XCTAssertNil(try watch.poll())
        var restarted = try FolderWatch(folder: root)
        XCTAssertNil(try restarted.poll())
        try write("receipt completed after restart", to: url)
        XCTAssertNil(try restarted.poll())
        XCTAssertEqual(try XCTUnwrap(restarted.poll()).stable, [:])
    }

    func testAlreadyAnnouncedArrivalCanRefreshWithoutBecomingAutomaticAgain() throws {
        let root = try folder()
        let url = root.appendingPathComponent("pending.txt")
        var watch = try FolderWatch(folder: root)
        try write("first draft", to: url)
        XCTAssertNil(try watch.poll())
        XCTAssertEqual(try XCTUnwrap(watch.poll()).stable.keys.sorted(), ["pending.txt"])
        try write("changed after manual review", to: url)
        XCTAssertNil(try watch.poll())
        XCTAssertEqual(try XCTUnwrap(watch.poll()).stable, [:])
    }

    func testReplacementOrProjectMarkerFailsClosed() throws {
        let root = try folder()
        var watch = try FolderWatch(folder: root)

        try FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertThrowsError(try watch.poll())

        let project = try folder()
        var projectWatch = try FolderWatch(folder: project)
        try write("// marker", to: project.appendingPathComponent("Package.swift"))
        XCTAssertThrowsError(try projectWatch.poll())
    }

    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FolderWatchTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        return root
    }

    private func write(_ contents: String, to url: URL) throws {
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }
}
