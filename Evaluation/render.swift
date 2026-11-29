import AppKit

// Make pixels from the transcript so a scan of a PNG exercises Vision OCR.
struct Fixture: Decodable {
    let id: String
    let format: String
    let text: String
}

func renderPNG(_ text: String) throws -> Data {
    let font = NSFont.systemFont(ofSize: 32)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
    let lines = text.components(separatedBy: "\n").map { NSAttributedString(string: $0, attributes: attributes) }
    let width = Int(ceil(lines.map { $0.size().width }.max() ?? 0)) + 64
    let height = lines.count * 48 + 64
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw RenderError("Cannot allocate fixture image.")
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    NSColor.white.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
    for (index, line) in lines.enumerated() {
        line.draw(at: NSPoint(x: 32, y: height - 32 - (index + 1) * 48))
    }
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw RenderError("Cannot encode fixture image.")
    }
    return png
}

struct RenderError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

do {
    guard CommandLine.arguments.count == 3 else { throw RenderError("Supply a manifest and an empty directory.") }
    let manifest = URL(fileURLWithPath: CommandLine.arguments[1])
    let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    guard try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty else {
        throw RenderError("The fixture directory must be empty.")
    }
    for fixture in try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: manifest)) {
        guard fixture.id.range(of: #"\A[a-z0-9]+(?:-[a-z0-9]+)*\z"#, options: .regularExpression) != nil,
              ["txt", "png"].contains(fixture.format) else {
            throw RenderError("Invalid fixture filename.")
        }
        let bytes = fixture.format == "png" ? try renderPNG(fixture.text) : Data(fixture.text.utf8)
        try bytes.write(to: folder.appendingPathComponent(fixture.id + "." + fixture.format), options: .withoutOverwriting)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
