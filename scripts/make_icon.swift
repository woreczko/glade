// Draws the Glade app icon: a white tile with two layered panes, a blue one behind
// frosted glass with a 2×2 of app tiles.
// Usage: swift scripts/make_icon.swift <output.png>
import AppKit

/// The macOS icon shape: a superellipse, whose corners flow into the sides (not plain arcs).
func squircle(_ r: NSRect, n: CGFloat = 5) -> NSBezierPath {
    let p = NSBezierPath()
    let a = r.width / 2, b = r.height / 2
    for i in 0...720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = r.midX + a * (ct < 0 ? -1 : 1) * pow(abs(ct), 2 / n)
        let y = r.midY + b * (st < 0 ? -1 : 1) * pow(abs(st), 2 / n)
        i == 0 ? p.move(to: NSPoint(x: x, y: y)) : p.line(to: NSPoint(x: x, y: y))
    }
    p.close()
    return p
}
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
let tileShape = squircle(tileRect)

/// White tile with a soft shadow.
func whiteTile() {
    let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.22); sh.shadowBlurRadius = 26; sh.shadowOffset = NSSize(width: 0, height: -10)
    NSGraphicsContext.current!.saveGraphicsState(); sh.set(); NSColor.white.setFill(); tileShape.fill(); NSGraphicsContext.current!.restoreGraphicsState()
    NSGraphicsContext.current!.saveGraphicsState(); tileShape.addClip()
    NSGradient(colors: [c(1, 1, 1), c(0.95, 0.96, 0.98)])!.draw(in: tileRect, angle: -90)

    NSGraphicsContext.current!.restoreGraphicsState()
}

/// Glass: blurred copy of `back` seen through `front`, pale tint, light rim.
func glass(back: NSBitmapImageRep, front: NSBezierPath, tint: NSColor, blur: CGFloat = 26) {
    let ci = CIImage(bitmapImageRep: back)!
    let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: ci.extent)
    let cg = CIContext().createCGImage(blurred, from: ci.extent)!
    NSGraphicsContext.current!.saveGraphicsState()
    front.addClip()
    // Hide the sharp shape under the pane: only its blurred copy should show through.
    c(0.97, 0.975, 0.985).setFill(); front.fill()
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
        NSGradient(colors: [c(0.3, 0.55, 1), blue])!.draw(in: NSBezierPath(roundedRect: NSRect(x: 357, y: 357, width: 475, height: 475), xRadius: 132, yRadius: 132), angle: -90)
    }
    let rep = newRep()
    draw(rep) {
        whiteTile()
        // A soft shadow under each pane, so they lift off the tile.
        let paneShadow = NSShadow()
        paneShadow.shadowColor = NSColor(srgbRed: 0.1, green: 0.2, blue: 0.55, alpha: 0.25)
        paneShadow.shadowBlurRadius = 30; paneShadow.shadowOffset = NSSize(width: 0, height: -14)
        NSGraphicsContext.current!.saveGraphicsState()
        paneShadow.set()
        NSGraphicsContext.current!.cgContext.draw(back.cgImage!, in: CGRect(x: 0, y: 0, width: S, height: S))
        NSGraphicsContext.current!.restoreGraphicsState()
        let front = NSBezierPath(roundedRect: NSRect(x: 192, y: 192, width: 475, height: 475), xRadius: 132, yRadius: 132)
        NSGraphicsContext.current!.saveGraphicsState()
        paneShadow.set()
        c(1, 1, 1).setFill(); front.fill()
        NSGraphicsContext.current!.restoreGraphicsState()
        glass(back: back, front: front, tint: c(0.55, 0.68, 1, 0.42))
        // A 2×2 of rounded app tiles on the glass.
        let t: CGFloat = 137, gap: CGFloat = 45
        let start = NSPoint(x: 192 + (475 - (t * 2 + gap)) / 2, y: 192 + (475 - (t * 2 + gap)) / 2)
        let tileShadow = NSShadow()
        tileShadow.shadowColor = NSColor(srgbRed: 0.1, green: 0.2, blue: 0.6, alpha: 0.3)
        tileShadow.shadowBlurRadius = 14; tileShadow.shadowOffset = NSSize(width: 0, height: -5)
        tileShadow.set()
        for i in 0..<4 {
            let r = NSRect(x: start.x + CGFloat(i % 2) * (t + gap), y: start.y + CGFloat(i / 2) * (t + gap), width: t, height: t)
            NSColor.white.withAlphaComponent(0.95).setFill()
            NSBezierPath(roundedRect: r, xRadius: 40, yRadius: 40).fill()
        }
    }
    save(rep, out)
}

