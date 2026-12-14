// Draws the Polana app icon: a green meadow tile with a 3×3 grid.
// Usage: swift scripts/make_icon.swift <output.png>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
NSGraphicsContext.current!.saveGraphicsState()
shadow.set()
NSColor(srgbRed: 0.2, green: 0.6, blue: 0.35, alpha: 1).setFill()
shape.fill()
NSGraphicsContext.current!.restoreGraphicsState()

NSGraphicsContext.current!.saveGraphicsState()
shape.addClip()
NSGradient(colors: [
    NSColor(srgbRed: 0.62, green: 0.88, blue: 0.45, alpha: 1),
    NSColor(srgbRed: 0.09, green: 0.50, blue: 0.36, alpha: 1),
])!.draw(in: body, angle: -90)
NSGradient(colors: [
    NSColor(srgbRed: 1, green: 0.97, blue: 0.72, alpha: 0.6),
    NSColor(srgbRed: 1, green: 0.97, blue: 0.72, alpha: 0),
])!.draw(fromCenter: NSPoint(x: 780, y: 820), radius: 0,
         toCenter: NSPoint(x: 780, y: 820), radius: 460, options: [])

let tile: CGFloat = 150, gap: CGFloat = 60
let total = tile * 3 + gap * 2
let origin = 512 - total / 2
for r in 0..<3 {
    for c in 0..<3 {
        let rect = NSRect(x: origin + CGFloat(c) * (tile + gap), y: origin + CGFloat(r) * (tile + gap),
                          width: tile, height: tile)
        NSColor.white.withAlphaComponent(0.93).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 42, yRadius: 42).fill()
    }
}
NSGraphicsContext.current!.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
