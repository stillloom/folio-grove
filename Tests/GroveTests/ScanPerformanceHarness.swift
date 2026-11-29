import AppKit
import Foundation
import XCTest
@testable import GroveCore
@testable import GroveReader

/// Opt-in driver copied into archived sources by scripts/scan-performance.
/// It never runs in the ordinary test suite unless explicitly selected.
final class ScanPerformanceHarness: XCTestCase {
    func testScanPerformance() async throws {
        guard let result = ProcessInfo.processInfo.environment["GROVE_SCAN_PERF_RESULT"] else {
            throw XCTSkip("No benchmark result path")
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("grove-scan-perf-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "Invoice 2048\nAmount due $18".write(to: root.appendingPathComponent("receipt.txt"), atomically: true, encoding: .utf8)
        try "Flight itinerary\nFlight number FG42".write(to: root.appendingPathComponent("itinerary.txt"), atomically: true, encoding: .utf8)
        try makeOCRFixture().write(to: root.appendingPathComponent("invoice-ocr.png"))

        let clock = ContinuousClock()
        let session = ScanSession()

        let coldStart = clock.now
        let cold = try await session.scan(root, model: .kev)
        let coldMilliseconds = milliseconds(coldStart.duration(to: clock.now))

        let warmStart = clock.now
        let warm = try await session.scan(root, model: .kev)
        let warmMilliseconds = milliseconds(warmStart.duration(to: clock.now))

        _ = try await session.scan(root, model: .builtin)
        let switchStart = clock.now
        let switched = try await session.scan(root, model: .kev)
        let switchMilliseconds = milliseconds(switchStart.duration(to: clock.now))

        try assertRealKevRows(cold)
        try assertRealKevRows(warm)
        try assertRealKevRows(switched)
        XCTAssertEqual(encoded(cold), encoded(warm), "warm scan must use exactly the cached proposals and stamps")
        XCTAssertEqual(sourceIdentities(cold), sourceIdentities(switched), "switching readers must preserve source rows and stamps")
        XCTAssertTrue(cold.contains { $0.original == "invoice-ocr.png" && $0.name.lowercased().contains("invoice") }, "the timed cold scan must read the rendered OCR fixture")

        let report: [String: Any] = [
            "commit": ProcessInfo.processInfo.environment["GROVE_SCAN_PERF_COMMIT"] ?? "unknown",
            "cold_ms": coldMilliseconds,
            "warm_ms": warmMilliseconds,
            "switch_kev_ms": switchMilliseconds,
            "rows": cold.count,
            "ocr": true,
            "kev_scored_rows": cold.count,
            "session": true,
        ]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])
        try data.write(to: URL(fileURLWithPath: result), options: .withoutOverwriting)
    }

    private func makeOCRFixture() throws -> Data {
        let image = NSImage(size: NSSize(width: 1600, height: 500))
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: image.size)).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 96), .foregroundColor: NSColor.black]
        NSAttributedString(string: "Invoice 2048", attributes: attributes).draw(at: NSPoint(x: 80, y: 180))
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { throw XCTSkip("Could not create OCR fixture") }
        return png
    }

    private func assertRealKevRows(_ rows: [Proposal]) throws {
        XCTAssertEqual(rows.count, 3, "all disposable fixture rows must be scanned")
        XCTAssertTrue(rows.allSatisfy { $0.reason.hasPrefix("Kev scored ") }, "each row must be a real Kev response, never a fallback")
    }

    private func encoded(_ rows: [Proposal]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try! encoder.encode(rows)
    }

    private func sourceIdentities(_ rows: [Proposal]) -> [String] {
        rows.map { $0.original + "|" + String(describing: $0.stamp) }.sorted()
    }

    private func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }
}
