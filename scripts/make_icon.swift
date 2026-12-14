// Draws the Glade app icon: a white tile with two layered panes, a blue one behind
// frosted glass with a 3×3 of app tiles.
// Usage: swift scripts/make_icon.swift <output.png>
import AppKit
import CoreImage

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let S: CGFloat = 1024
func newRep() -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4,
                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}
func draw(_ rep: NSBitmapImageRep, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    body()
    NSGraphicsContext.restoreGraphicsState()
}
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
let tileRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let tileShape = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

/// White tile with a soft shadow and a faint top light.
func whiteTile() {
    let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.22); sh.shadowBlurRadius = 26; sh.shadowOffset = NSSize(width: 0, height: -10)
    NSGraphicsContext.current!.saveGraphicsState(); sh.set(); NSColor.white.setFill(); tileShape.fill(); NSGraphicsContext.current!.restoreGraphicsState()
    NSGraphicsContext.current!.saveGraphicsState(); tileShape.addClip()
    NSGradient(colors: [c(1, 1, 1), c(0.96, 0.97, 0.98)])!.draw(in: tileRect, angle: -90)
    // A soft round blue glow behind the panes.
    NSGradient(colors: [c(0.3, 0.5, 1, 0.85), c(0.4, 0.6, 1, 0.35), c(0.55, 0.7, 1, 0)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(fromCenter: NSPoint(x: 512, y: 500), radius: 0, toCenter: NSPoint(x: 512, y: 500), radius: 400, options: [])
    NSGraphicsContext.current!.restoreGraphicsState()
}

/// Glass: blurred copy of `back` seen through `front`, pale tint, light rim.
func glass(back: NSBitmapImageRep, front: NSBezierPath, tint: NSColor, blur: CGFloat = 34) {
    let ci = CIImage(bitmapImageRep: back)!
    let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: ci.extent)
    let cg = CIContext().createCGImage(blurred, from: ci.extent)!
    NSGraphicsContext.current!.saveGraphicsState()
    front.addClip()
    tint.setFill(); front.fill()
    NSGraphicsContext.current!.cgContext.setAlpha(0.85)
    NSGraphicsContext.current!.cgContext.draw(cg, in: CGRect(x: 0, y: 0, width: S, height: S))
    NSGraphicsContext.current!.cgContext.setAlpha(1)
    NSGradient(colors: [c(1, 1, 1, 0.45), c(1, 1, 1, 0)])!.draw(in: front, angle: -90)
    NSGraphicsContext.current!.restoreGraphicsState()
    c(1, 1, 1, 0.7).setStroke(); front.lineWidth = 4; front.stroke()
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
}

let blue = c(0.12, 0.36, 1), teal = c(0.1, 0.75, 0.7), green = c(0.2, 0.72, 0.38)

// A: two panes — a blue tile behind, a frosted tile in front with four dots.
do {
    let back = newRep()
    draw(back) {
        NSGradient(colors: [c(0.3, 0.55, 1), blue])!.draw(in: NSBezierPath(roundedRect: NSRect(x: 420, y: 400, width: 330, height: 330), xRadius: 90, yRadius: 90), angle: -90)
    }
    let rep = newRep()
    draw(rep) {
        whiteTile()
        NSGraphicsContext.current!.cgContext.draw(back.cgImage!, in: CGRect(x: 0, y: 0, width: S, height: S))
        let front = NSBezierPath(roundedRect: NSRect(x: 270, y: 260, width: 360, height: 360), xRadius: 100, yRadius: 100)
        glass(back: back, front: front, tint: c(0.82, 0.88, 1, 0.75))
        // A 3×3 of rounded app tiles on the glass.
        let t: CGFloat = 74, gap: CGFloat = 24
        let start = NSPoint(x: 270 + (360 - (t * 3 + gap * 2)) / 2, y: 260 + (360 - (t * 3 + gap * 2)) / 2)
        let tileShadow = NSShadow()
        tileShadow.shadowColor = NSColor(srgbRed: 0.1, green: 0.2, blue: 0.6, alpha: 0.22)
        tileShadow.shadowBlurRadius = 10; tileShadow.shadowOffset = NSSize(width: 0, height: -3)
        tileShadow.set()
        for i in 0..<9 {
            let r = NSRect(x: start.x + CGFloat(i % 3) * (t + gap), y: start.y + CGFloat(i / 3) * (t + gap), width: t, height: t)
            NSColor.white.withAlphaComponent(0.95).setFill()
            NSBezierPath(roundedRect: r, xRadius: 21, yRadius: 21).fill()
        }
    }
    save(rep, out)
}

