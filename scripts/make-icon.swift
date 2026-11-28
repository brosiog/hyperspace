import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = root.appendingPathComponent(".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { continue }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let side = CGFloat(pixels)
        let rect = NSRect(x: side * 0.08, y: side * 0.08, width: side * 0.84, height: side * 0.84)
        let path = NSBezierPath(roundedRect: rect, xRadius: side * 0.19, yRadius: side * 0.19)
        NSGradient(starting: NSColor(red: 0.37, green: 0.49, blue: 1, alpha: 1), ending: NSColor(red: 0.18, green: 0.26, blue: 0.8, alpha: 1))?.draw(in: path, angle: -80)
        let text = "⌘" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: side * 0.58, weight: .medium), .foregroundColor: NSColor.white]
        let dimensions = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: (side - dimensions.width) / 2, y: (side - dimensions.height) / 2 + side * 0.01), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        if let png = bitmap.representation(using: .png, properties: [:]) {
            let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
            try png.write(to: folder.appendingPathComponent(name))
        }
    }
}
