// Draws the Glade app icon: a white tile with two layered panes, a blue one behind
// frosted glass with a 2×2 of app tiles.
// Usage: swift scripts/make_icon.swift <output.png>
import AppKit
import SwiftUI

/// The macOS icon shape: Apple's continuous-corner rounded square. A corner of 26% of the side
/// matches the system icons' outline to the pixel (measured against Apps.app at 1024 px).
func squircle(_ r: NSRect) -> NSBezierPath {
    NSBezierPath(cgPath: RoundedRectangle(cornerRadius: r.width * 214 / 824, style: .continuous).path(in: r).cgPath)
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
/// `--dark`: the graphite variant of the same icon.
let dark = CommandLine.arguments.contains("--dark")
let tileShape = squircle(tileRect)

/// White tile with a soft shadow.
func whiteTile() {
    let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.22); sh.shadowBlurRadius = 26; sh.shadowOffset = NSSize(width: 0, height: -10)
    NSGraphicsContext.current!.saveGraphicsState(); sh.set(); NSColor.white.setFill(); tileShape.fill(); NSGraphicsContext.current!.restoreGraphicsState()
    NSGraphicsContext.current!.saveGraphicsState(); tileShape.addClip()
    if dark {
        NSGradient(colors: [c(0.22, 0.23, 0.26), c(0.1, 0.105, 0.12)])!.draw(in: tileRect, angle: -90)
    } else {
        NSGradient(colors: [c(1, 1, 1), c(0.95, 0.96, 0.98)])!.draw(in: tileRect, angle: -90)
    }

    NSGraphicsContext.current!.restoreGraphicsState()
    if dark { c(1, 1, 1, 0.14).setStroke(); let rim = squircle(tileRect.insetBy(dx: 2, dy: 2)); rim.lineWidth = 4; rim.stroke() }
}

/// Glass: blurred copy of `back` seen through `front`, pale tint, light rim.
func glass(back: NSBitmapImageRep, front: NSBezierPath, tint: NSColor, blur: CGFloat = 26) {
    let ci = CIImage(bitmapImageRep: back)!
    let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: ci.extent)
    let cg = CIContext().createCGImage(blurred, from: ci.extent)!
    NSGraphicsContext.current!.saveGraphicsState()
    front.addClip()
    // Hide the sharp shape under the pane: only its blurred copy should show through.
    (dark ? c(0.15, 0.16, 0.19) : c(0.97, 0.975, 0.985)).setFill(); front.fill()
    tint.setFill(); front.fill()
    NSGraphicsContext.current!.cgContext.setAlpha(0.85)
    NSGraphicsContext.current!.cgContext.draw(cg, in: CGRect(x: 0, y: 0, width: S, height: S))
    NSGraphicsContext.current!.cgContext.setAlpha(1)
    NSGradient(colors: [c(1, 1, 1, dark ? 0.22 : 0.45), c(1, 1, 1, 0)])!.draw(in: front, angle: -90)
    NSGraphicsContext.current!.restoreGraphicsState()
    c(1, 1, 1, dark ? 0.4 : 0.7).setStroke(); front.lineWidth = 4; front.stroke()
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
}

let blue = c(0.12, 0.36, 1), teal = c(0.1, 0.75, 0.7), green = c(0.2, 0.72, 0.38)

// A: two panes — a blue tile behind, a frosted tile in front with four dots.
do {
    let back = newRep()
    draw(back) {
        NSGradient(colors: [c(0.3, 0.55, 1), blue])!.draw(in: squircle(NSRect(x: 357, y: 357, width: 475, height: 475)), angle: -90)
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
        let front = squircle(NSRect(x: 192, y: 192, width: 475, height: 475))
        NSGraphicsContext.current!.saveGraphicsState()
        paneShadow.set()
        (dark ? c(0.15, 0.16, 0.19) : c(1, 1, 1)).setFill(); front.fill()
        NSGraphicsContext.current!.restoreGraphicsState()
        glass(back: back, front: front, tint: dark ? c(0.3, 0.45, 1, 0.35) : c(0.55, 0.68, 1, 0.42))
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
            // Nested corners: the tile's radius is the pane's minus the gap to its edge, so both share a centre.
            let paneRadius = 475.0 * 214 / 824, inset = start.x - 192
            NSBezierPath(cgPath: RoundedRectangle(cornerRadius: paneRadius - inset, style: .continuous).path(in: r).cgPath).fill()
        }
    }
    save(rep, out)
}

