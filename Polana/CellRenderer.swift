import AppKit

/// How one grid cell is drawn. Changing any value re-renders every cell.
nonisolated struct CellStyle: Hashable {
    let iconPt: CGFloat
    let labelWidthPt: CGFloat
    let fontPt: CGFloat
    let showName: Bool
    let scale: CGFloat

    /// Room around the icon for its soft shadow.
    var pad: CGFloat { (iconPt * 0.14).rounded() }
    var labelHeight: CGFloat { showName ? (fontPt * 1.5).rounded(.up) : 0 }
    var labelGap: CGFloat { showName ? (iconPt * 0.1).rounded() - pad * 0.6 : 0 }
    var size: CGSize {
        CGSize(width: max(iconPt + pad * 2, labelWidthPt).rounded(.up),
               height: (pad + iconPt + pad * 0.6 + max(0, labelGap) + labelHeight + 4).rounded(.up))
    }
    /// Where the icon square sits inside the cell bitmap (AppKit coordinates, origin bottom-left).
    var iconRect: NSRect {
        let s = size
        return NSRect(x: ((s.width - iconPt) / 2).rounded(), y: s.height - pad - iconPt, width: iconPt, height: iconPt)
    }
}

/// Draws each app's icon, its shadow and its name into one bitmap, once.
///
/// The grid then shows plain images: no live shadows and no text layout per
/// frame, so paging and the open animation stay at the display's full rate.
nonisolated final class CellRenderer: @unchecked Sendable {
    static let shared = CellRenderer()

    private let lock = NSLock()
    private var cache: [String: NSImage] = [:]
    private var currentStyle: CellStyle?

    func image(for item: AppItem, style: CellStyle) -> NSImage {
        cached(key: item.id, style: style) { render(name: item.name, style: style) { rect in
            Self.drawIcon(item, in: rect)
        } }
    }

    func image(for folder: FolderItem, style: CellStyle) -> NSImage {
        let key = folder.id + "|" + folder.name + "|" + folder.apps.prefix(9).map(\.id).joined(separator: ",")
        return cached(key: key, style: style) { render(name: folder.name, style: style) { rect in
            Self.drawFolder(folder, in: rect)
        } }
    }

    /// Icon alone with its shadow, for the bigger copy that follows the pointer while dragging.
    func dragImage(for entry: GridEntry, style: CellStyle) -> NSImage {
        let bare = CellStyle(iconPt: style.iconPt, labelWidthPt: 0, fontPt: style.fontPt, showName: false, scale: style.scale)
        switch entry {
        case .app(let a): return cached(key: "drag|" + a.id, style: style) {
            render(name: "", style: bare) { Self.drawIcon(a, in: $0) }
        }
        case .folder(let f): return render(name: "", style: bare) { Self.drawFolder(f, in: $0) }
        }
    }

    /// Render everything ahead of time, off the main thread.
    func prewarm(_ entries: [GridEntry], style: CellStyle) {
        for entry in entries {
            switch entry {
            case .app(let a): _ = image(for: a, style: style)
            case .folder(let f):
                _ = image(for: f, style: style)
                for app in f.apps { _ = image(for: app, style: style) }
            }
        }
    }

    func clear() {
        lock.lock()
        cache.removeAll()
        currentStyle = nil
        lock.unlock()
    }

    // MARK: - Private

    private func cached(key: String, style: CellStyle, make: () -> NSImage) -> NSImage {
        lock.lock()
        if currentStyle == style, let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let image = make()
        lock.lock()
        if currentStyle != style {
            cache.removeAll()
            currentStyle = style
        }
        cache[key] = image
        lock.unlock()
        return image
    }

    private func render(name: String, style s: CellStyle, drawIcon: (NSRect) -> Void) -> NSImage {
        let size = s.size
        let pw = Int((size.width * s.scale).rounded(.up))
        let ph = Int((size.height * s.scale).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return NSImage(size: size) }

        ctx.scaleBy(x: s.scale, y: s.scale)
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

        // Soft, wide, low shadow: the icon floats a little instead of sitting on a dark smudge.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
        shadow.shadowBlurRadius = s.iconPt * 0.11
        shadow.shadowOffset = NSSize(width: 0, height: -s.iconPt * 0.035)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        drawIcon(s.iconRect)
        ctx.endTransparencyLayer()
        NSGraphicsContext.restoreGraphicsState()

        if s.showName && !name.isEmpty {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byTruncatingTail
            // A gentle glow rather than a hard drop shadow keeps white text readable on light wallpapers.
            let glow = NSShadow()
            glow.shadowColor = NSColor.black.withAlphaComponent(0.32)
            glow.shadowBlurRadius = 3
            glow.shadowOffset = NSSize(width: 0, height: -0.5)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: s.fontPt, weight: .medium),
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph,
                .shadow: glow,
                .kern: 0.1,
            ]
            let labelRect = NSRect(x: 3, y: 3, width: size.width - 6, height: s.labelHeight)
            (name as NSString).draw(with: labelRect,
                                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                    attributes: attributes)
        }

        NSGraphicsContext.restoreGraphicsState()
        guard let cg = ctx.makeImage() else { return NSImage(size: size) }
        return NSImage(cgImage: cg, size: size)
    }

    private static func drawIcon(_ item: AppItem, in rect: NSRect) {
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                  respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    /// Launchpad-style folder: a frosted rounded square with up to nine tiny icons.
    private static func drawFolder(_ folder: FolderItem, in rect: NSRect) {
        let box = rect.insetBy(dx: rect.width * 0.06, dy: rect.width * 0.06)
        let radius = box.width * 0.225
        let shape = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
        NSColor.white.withAlphaComponent(0.26).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.35).setStroke()
        shape.lineWidth = max(1, box.width * 0.012)
        shape.stroke()

        let mini = box.width * 0.235
        let gap = box.width * 0.065
        let grid = mini * 3 + gap * 2
        let originX = box.midX - grid / 2
        let topY = box.midY + grid / 2
        for (i, app) in folder.apps.prefix(9).enumerated() {
            let r = i / 3, c = i % 3
            let cell = NSRect(x: originX + CGFloat(c) * (mini + gap),
                              y: topY - CGFloat(r + 1) * mini - CGFloat(r) * gap,
                              width: mini, height: mini)
            drawIcon(app, in: cell)
        }
    }
}
