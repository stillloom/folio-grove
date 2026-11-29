import Foundation

public enum Sample {
    public static func create() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Grove Sample " + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let files = ["download-01.txt": "Juniper Studio Invoice 2048\nAmount due $320", "confirmation.txt": "Kyoto Hotel Reservation\nCheck-in April 17", "untitled.md": "Garden planting notes\nRosemary, sage, lavender", "receipt_002.txt": "Cedar Books Receipt\nCollected essays $18", "export.txt": "Spring field itinerary\nWalk along the coast", "attachment.txt": "Hotel reservation and invoice\nReview this mixed document."]
        for (name, content) in files { try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        return root
    }
}
