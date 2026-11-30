import CoreGraphics
import Foundation
import Vision

/// A deliberately small, local-only vocabulary for photographs where OCR has
/// nothing useful to say.  The classifier is allowed to abstain often: a
/// misleading name is worse than retaining the camera-provided one.
struct PhotoScene {
    struct Label: Equatable {
        let identifier: String
        let confidence: Float
    }

    private static let names: [String: String] = [
        "beach": "Beach",
        "bridge": "Bridge",
        "building": "Building",
        "cat": "Cat",
        "dog": "Dog",
        "flower": "Flower",
        "forest": "Forest",
        "lake": "Lake",
        "landscape": "Landscape",
        "mountain": "Mountain",
        "ocean": "Ocean",
        "park": "Park",
        "person": "Portrait",
        "portrait": "Portrait",
        "road": "Road",
        "sky": "Sky",
        "sunset": "Sunset",
        "tree": "Tree",
        "waterfall": "Waterfall"
    ]

    /// The confidence gap avoids choosing between visually similar labels such
    /// as "lake" and "ocean".  Identifiers are normalized because Vision may
    /// include hierarchy components in a future model revision.
    static func suggestion(from labels: [Label]) -> String? {
        let ranked = labels.sorted { $0.confidence > $1.confidence }
        guard let best = ranked.first,
              let component = best.identifier.lowercased().split(separator: "/").last.map(String.init),
              let name = names[component],
              best.confidence >= 0.88,
              ranked.dropFirst().first.map({ best.confidence - $0.confidence >= 0.12 }) ?? true else {
            return nil
        }
        return name + " photo"
    }

    static func suggestion(for image: CGImage) -> String? {
        let request = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return nil }
        let labels = (request.results ?? []).map { Label(identifier: $0.identifier, confidence: $0.confidence) }
        return suggestion(from: labels)
    }
}
