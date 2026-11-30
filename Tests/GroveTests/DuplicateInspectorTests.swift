import Foundation
import XCTest
@testable import GroveCore

final class DuplicateInspectorTests: XCTestCase {
    private var roots: [URL] = []

    override func tearDown() {
        for root in roots { try? FileManager.default.removeItem(at: root) }
        roots.removeAll()
        super.tearDown()
    }

    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("DuplicateInspectorTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        roots.append(root)
        return root
    }

    private func proposal(_ name: String, in root: URL) throws -> Proposal {
        let url = root.appendingPathComponent(name)
        return Proposal(original: name, name: name, shelf: .review, reason: "test", stamp: try XCTUnwrap(fingerprint(url)))
    }

    func testGroupsIdenticalBytesRatherThanMatchingNamesOrSizes() async throws {
        let root = try folder()
        try Data([0, 1, 2, 3]).write(to: root.appendingPathComponent("copy-a.bin"))
        try Data([0, 1, 2, 3]).write(to: root.appendingPathComponent("copy-b.bin"))
        try Data([3, 2, 1, 0]).write(to: root.appendingPathComponent("same-size.bin"))
        try Data([0, 1, 2, 3]).write(to: root.appendingPathComponent("not-displayed.bin"))

        let displayed = try ["copy-a.bin", "copy-b.bin", "same-size.bin"].map { try proposal($0, in: root) }
        let groups = try await DuplicateInspector().inspect(displayedProposals: displayed, in: root)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].files.map(\.original), ["copy-a.bin", "copy-b.bin"])
    }

    func testSkipsStaleAndSymlinkProposals() async throws {
        let root = try folder()
        let outside = try folder().appendingPathComponent("outside.bin")
        try Data("same".utf8).write(to: root.appendingPathComponent("first.bin"))
        try Data("same".utf8).write(to: root.appendingPathComponent("second.bin"))
        try Data("same".utf8).write(to: outside)
        let first = try proposal("first.bin", in: root)
        let stale = try proposal("second.bin", in: root)
        try Data("changed".utf8).write(to: root.appendingPathComponent("second.bin"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link.bin"), withDestinationURL: outside)
        let linked = Proposal(original: "link.bin", name: "link.bin", shelf: .review, reason: "test", stamp: first.stamp)

        let groups = try await DuplicateInspector().inspect(displayedProposals: [first, stale, linked], in: root)
        XCTAssertTrue(groups.isEmpty)
    }

    func testRejectsProjectFoldersUsingExistingSafetyCheck() async throws {
        let root = try folder()
        try Data("same".utf8).write(to: root.appendingPathComponent("a.txt"))
        try Data("same".utf8).write(to: root.appendingPathComponent("b.txt"))
        try Data().write(to: root.appendingPathComponent("Package.swift"))
        let displayed = try ["a.txt", "b.txt"].map { try proposal($0, in: root) }

        do {
            _ = try await DuplicateInspector().inspect(displayedProposals: displayed, in: root)
            XCTFail("Expected project folder validation to fail")
        } catch {}
    }
}
