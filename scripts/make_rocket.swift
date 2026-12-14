// Draws Glade's alternative "rocket" app icon: a brushed silver tile with a flat dark rocket.
// Our own drawing in the spirit of the classic launcher icon, not a copy of it.
// Usage: swift scripts/make_rocket.swift out.png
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

let S: CGFloat = 1024
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let center = NSPoint(x: 512, y: 512)

// Outer rim: a thin dark ring with a drop shadow.
let outer = squircle(NSRect(x: 100, y: 100, width: 824, height: 824))
let shadow = NSShadow()
shadow.shadowColor = c(0, 0, 0, 0.22); shadow.shadowBlurRadius = 26; shadow.shadowOffset = NSSize(width: 0, height: -10)
NSGraphicsContext.saveGraphicsState(); shadow.set(); c(0.55, 0.56, 0.58).setFill(); outer.fill()
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.saveGraphicsState(); outer.addClip()
NSGradient(colors: [c(0.93, 0.93, 0.94), c(0.6, 0.61, 0.63)])!.draw(in: outer.bounds, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Inner face: brushed metal, slightly recessed (darker at the top edge).
let face = outer
NSGraphicsContext.saveGraphicsState(); face.addClip()
NSGradient(colors: [c(0.66, 0.67, 0.69), c(0.86, 0.87, 0.88), c(0.8, 0.81, 0.83)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: face.bounds, angle: -90)
// Radial sheen and fine concentric brushing.
NSGradient(colors: [c(1, 1, 1, 0.28), c(1, 1, 1, 0)])!
    .draw(fromCenter: NSPoint(x: 470, y: 600), radius: 0, toCenter: center, radius: 380, options: [])
for r in stride(from: CGFloat(20), to: 560, by: 6) {
    let ring = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    ring.lineWidth = 1
    c(1, 1, 1, Int(r) % 12 == 0 ? 0.05 : 0.0).setStroke(); ring.stroke()
}
NSGraphicsContext.restoreGraphicsState()
// The same thin light rim as the other Glade icons.
c(1, 1, 1, 0.45).setStroke()
let rim = squircle(NSRect(x: 102, y: 102, width: 820, height: 820))
rim.lineWidth = 4; rim.stroke()

// Rocket: one flat dark silhouette, pointing to the upper right.
ctx.saveGState()
ctx.translateBy(x: 505, y: 490)
ctx.rotate(by: -.pi / 4)

let hull = NSBezierPath()
hull.move(to: NSPoint(x: 0, y: 285))                       // nose
hull.curve(to: NSPoint(x: 78, y: 40), controlPoint1: NSPoint(x: 62, y: 230), controlPoint2: NSPoint(x: 84, y: 130))
hull.line(to: NSPoint(x: 74, y: -60))
// right fin
hull.curve(to: NSPoint(x: 150, y: -175), controlPoint1: NSPoint(x: 125, y: -90), controlPoint2: NSPoint(x: 150, y: -130))
hull.line(to: NSPoint(x: 150, y: -195))
hull.curve(to: NSPoint(x: 58, y: -140), controlPoint1: NSPoint(x: 115, y: -175), controlPoint2: NSPoint(x: 80, y: -160))
hull.line(to: NSPoint(x: -58, y: -140))
// left fin
hull.curve(to: NSPoint(x: -150, y: -195), controlPoint1: NSPoint(x: -80, y: -160), controlPoint2: NSPoint(x: -115, y: -175))
hull.line(to: NSPoint(x: -150, y: -175))
hull.curve(to: NSPoint(x: -74, y: -60), controlPoint1: NSPoint(x: -150, y: -130), controlPoint2: NSPoint(x: -125, y: -90))
hull.line(to: NSPoint(x: -78, y: 40))
hull.curve(to: NSPoint(x: 0, y: 285), controlPoint1: NSPoint(x: -84, y: 130), controlPoint2: NSPoint(x: -62, y: 230))
hull.close()
// Porthole cut out of the hull.
hull.append(NSBezierPath(ovalIn: NSRect(x: -36, y: 70, width: 72, height: 72)).reversed)
hull.windingRule = .evenOdd

// Exhaust: a small pointed flame below the hull.
let flame = NSBezierPath()
flame.move(to: NSPoint(x: -40, y: -162))
flame.curve(to: NSPoint(x: 0, y: -300), controlPoint1: NSPoint(x: -44, y: -215), controlPoint2: NSPoint(x: -20, y: -260))
flame.curve(to: NSPoint(x: 40, y: -162), controlPoint1: NSPoint(x: 20, y: -260), controlPoint2: NSPoint(x: 44, y: -215))
flame.close()

let ink = c(0.24, 0.25, 0.27)
// A faint light edge below the shapes makes them look pressed into the metal.
let emboss = NSShadow()
emboss.shadowColor = c(1, 1, 1, 0.45); emboss.shadowBlurRadius = 2; emboss.shadowOffset = NSSize(width: -3, height: -3)
NSGraphicsContext.saveGraphicsState(); emboss.set(); ink.setFill(); hull.fill(); flame.fill()
NSGraphicsContext.restoreGraphicsState()

ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
