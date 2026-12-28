// Draws the picture behind the icons in Wams.dmg: swift dmg/draw.swift dmg/background.tiff
import AppKit
let size = NSSize(width: 480, height: 640)
func ink(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
func words(_ s: String, _ y: Double, _ font: NSFont, _ color: NSColor) {
    let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineSpacing = 3
    (s as NSString).draw(in: NSRect(x: 40, y: y, width: 400, height: 60), withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
}
func draw() {
    ink(0.985, 0.985, 1).setFill(); NSRect(origin: .zero, size: size).fill()
    // The app's own light, soft around the edge.
    for (x, y, c) in [(0.0, 0.0, ink(0.35, 0.55, 1, 0.34)), (480, 0, ink(0.75, 0.4, 1, 0.3)), (480, 640, ink(1, 0.45, 0.6, 0.3)), (0, 640, ink(0.3, 0.8, 0.95, 0.3))] {
        NSGradient(starting: c, ending: c.withAlphaComponent(0))!.draw(fromCenter: NSPoint(x: x, y: y), radius: 0, toCenter: NSPoint(x: x, y: y), radius: 300, options: [])
    }
    // Where to drop it, with an arrow cut into the top.
    let box = NSBezierPath(roundedRect: NSRect(x: 90, y: 268, width: 300, height: 212), xRadius: 22, yRadius: 22)
    ink(0.36, 0.4, 0.85, 0.15).setFill(); box.fill()
    let a = NSBezierPath(); a.move(to: NSPoint(x: 240, y: 318))
    for (x, y) in [(212.0, 291.0), (229, 291), (229, 258), (251, 258), (251, 291), (268, 291)] { a.line(to: NSPoint(x: x, y: y)) }
    a.close(); a.lineJoinStyle = .round; a.lineWidth = 5; ink(0.36, 0.4, 0.85).set(); a.stroke(); a.fill()
    words("Drag Wams onto Applications", 28, .systemFont(ofSize: 17, weight: .semibold), ink(0.12, 0.12, 0.2))
    words("First time opening it: click Done, then go to\nSystem Settings > Privacy & Security > Open Anyway", 500, .systemFont(ofSize: 12), ink(0.25, 0.25, 0.35))
}
let out = NSImage(size: size)
for k in [1, 2] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 480 * k, pixelsHigh: 640 * k, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = size
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: r)!.cgContext
    g.translateBy(x: 0, y: 640); g.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true); draw()
    NSGraphicsContext.restoreGraphicsState(); out.addRepresentation(r)
}
try! out.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
