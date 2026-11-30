import Foundation

/// Disposable, fictional documents for the welcome-screen walkthrough.
///
/// Each call gets a fresh directory so filing or undoing the walkthrough never
/// touches the person's chosen files (or a prior walkthrough).
public enum Sample {
    public static func create() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolioGrove-Sample-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let files = [
            ("download-2048.txt", "Invoice FG-2048\nJuniper Studio\nAmount due: $320.00\nDue April 30"),
            ("hotel-confirmation.txt", "Hotel reservation\nHana Shore Inn\nReservation code: HANA-85\nCheck-in April 17"),
            ("garden-notes.md", "Garden planting notes\nRosemary, sage, lavender\nWater the new beds on Saturday."),
            ("bookshop-receipt.txt", "Receipt\nCedar Books\nCollected essays\nTotal: $18.00"),
            ("weekend-itinerary.txt", "Flight itinerary\nFlight number: FG42\nDepart Friday morning\nReturn Sunday evening."),
            ("travel-expense-question.txt", "Hotel reservation and invoice\nWhich collection should this mixed document use?")
        ]
        for (name, content) in files {
            try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return root
    }
}
