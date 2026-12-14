import OSLog
import AppKit
import SwiftUI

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
    var size: CGSize {
        CGSize(width: max(iconPt + pad * 2, labelWidthPt).rounded(.up),
               height: showName
                   // The app art ends about 9% above the icon square's bottom; the name starts just below the search highlight frame.
                   ? (pad + iconPt * 1.03 + labelHeight + 4).rounded(.up)
                   : (pad + iconPt + pad * 0.6).rounded(.up))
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
    /// The newest bitmap of each cell and the style it was drawn for.
    private var cache: [String: (style: CellStyle, image: NSImage)] = [:]
    private var pending = Set<String>()
    private var notifyScheduled = false
    private let queue = DispatchQueue(label: "pl.glade.cells", qos: .userInitiated)

    /// Posted on the main thread when sharper bitmaps for a new size are ready.
    static let didRender = Notification.Name("GladeCellsRendered")

    func image(for item: AppItem, style: CellStyle, isNew: Bool = false) -> NSImage {
        cached(key: isNew ? "new|" + item.id : item.id, style: style) { self.render(name: item.name, style: style, isNew: isNew) { rect in
            Self.drawIcon(item, in: rect)
        } }
    }

    func image(for folder: FolderItem, style: CellStyle) -> NSImage {
        cached(key: folderKey(folder), style: style) { self.render(name: folder.name, style: style) { rect in
            Self.drawFolder(folder, in: rect)
        } }
    }

    /// Icon alone with its shadow, for the bigger copy that follows the pointer while dragging.
    func dragImage(for entry: GridEntry, style: CellStyle) -> NSImage {
        let bare = CellStyle(iconPt: style.iconPt, labelWidthPt: 0, fontPt: style.fontPt, showName: false, scale: style.scale)
        switch entry {
        case .app(let a): return cached(key: "drag|" + a.id, style: style) {
            self.render(name: "", style: bare) { Self.drawIcon(a, in: $0) }
        }
        case .folder(let f): return cached(key: "drag|" + folderKey(f), style: style) {
            self.render(name: "", style: bare) { Self.drawFolder(f, in: $0) }
        }
        }
    }

    /// Render everything ahead of time on the cell queue. Queued runs go one after another,
    /// so a second request finds the first one's work done instead of drawing it all again.
    func prewarmInBackground(_ entries: [GridEntry], style: CellStyle) {
        queue.async { [self] in
            prewarm(entries, style: style)
            prune(keeping: entries)
        }
    }

    /// Asleep: keep only what the first open shows (the pages around where it opens);
    /// the rest is drawn again in the background as soon as Glade opens.
    func trim(keeping entries: [GridEntry]) {
        queue.async { [self] in
            lock.lock(); let before = cache.count; lock.unlock()
            prune(keeping: entries)
            lock.lock(); let after = cache.count; lock.unlock()
            Logger(subsystem: "pl.glade.Glade", category: "memory")
                .notice("Trimmed icon bitmaps \(before) → \(after) (kept \(entries.count) entries)")
        }
    }

    /// Drop bitmaps of apps that are gone, renamed folders and old drag images.
    private func prune(keeping entries: [GridEntry]) {
        var keep = Set<String>()
        for entry in entries {
            switch entry {
            case .app(let a): keep.formUnion([a.id, "new|" + a.id])
            case .folder(let f):
                keep.insert(folderKey(f))
                f.apps.forEach { keep.formUnion([$0.id, "new|" + $0.id]) }
            }
        }
        lock.lock()
        cache = cache.filter { keep.contains($0.key) }
        lock.unlock()
    }

    private func prewarm(_ entries: [GridEntry], style: CellStyle) {
        func warmApp(_ a: AppItem) {
            warm(key: a.id, style: style) { self.render(name: a.name, style: style) { Self.drawIcon(a, in: $0) } }
        }
        for entry in entries {
            switch entry {
            case .app(let a): warmApp(a)
            case .folder(let f):
                warm(key: folderKey(f), style: style) {
                    self.render(name: f.name, style: style) { Self.drawFolder(f, in: $0) }
                }
                f.apps.forEach(warmApp)
            }
        }
    }

    private func folderKey(_ folder: FolderItem) -> String {
        folder.id + "|" + folder.name + "|" + folder.apps.prefix(9).map(\.id).joined(separator: ",")
    }

    func clear() {
        lock.lock()
        cache.removeAll()
        pending.removeAll()
        lock.unlock()
    }

    // MARK: - Private

    /// A hit returns at once. While sizes change (slider, grid steppers) the previous bitmap is
    /// returned and shown scaled, and the sharp one is drawn in the background; the grid is told
    /// when it is ready. Only a cell never seen before is drawn on the spot.
    private func cached(key: String, style: CellStyle, make: @escaping () -> NSImage) -> NSImage {
        lock.lock()
        if let hit = cache[key] {
            if hit.style == style { lock.unlock(); return hit.image }
            let stale = hit.image
            let pendingKey = key + "#" + String(style.hashValue)
            if !pending.contains(pendingKey) {
                pending.insert(pendingKey)
                queue.async { [self] in
                    let image = autoreleasepool { make() }
                    lock.lock()
                    pending.remove(pendingKey)
                    cache[key] = (style, image)
                    let shouldNotify = !notifyScheduled
                    notifyScheduled = true
                    lock.unlock()
                    if shouldNotify {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
                            lock.lock(); notifyScheduled = false; lock.unlock()
                            NotificationCenter.default.post(name: Self.didRender, object: nil)
                        }
                    }
                }
            }
            lock.unlock()
            return stale
        }
        lock.unlock()
        let image = make()
        lock.lock()
        cache[key] = (style, image)
        lock.unlock()
        return image
    }

    /// Prewarm path: draw right here (already off the main thread) unless it is current.
    private func warm(key: String, style: CellStyle, make: () -> NSImage) {
        lock.lock()
        let current = cache[key]?.style == style
        lock.unlock()
        guard !current else { return }
        // Off the main thread nothing drains autoreleased icons, so without a pool
        // every decoded icon stays alive until the whole prewarm ends.
        let image = autoreleasepool { make() }
        lock.lock()
        cache[key] = (style, image)
        lock.unlock()
    }

    private func render(name: String, style s: CellStyle, isNew: Bool = false, drawIcon: (NSRect) -> Void) -> NSImage {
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
            let label = NSMutableAttributedString()
            if isNew {
                // Launchpad's mark for a newly installed app: a small blue dot before the name.
                var dot = attributes
                dot[.foregroundColor] = NSColor(srgbRed: 0.25, green: 0.6, blue: 1, alpha: 1)
                dot[.font] = NSFont.systemFont(ofSize: s.fontPt * 0.75, weight: .bold)
                dot[.baselineOffset] = s.fontPt * 0.08
                label.append(NSAttributedString(string: "●\u{2009}", attributes: dot))
            }
            label.append(NSAttributedString(string: name, attributes: attributes))
            label.draw(with: labelRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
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
        let mini = box.width * 0.235
        let gap = box.width * 0.065
        let grid = mini * 3 + gap * 2
        // Nested corners: the folder's radius is a mini icon's visible corner plus the gap from the
        // folder's edge to that icon's art (icon art is 80.6% of its square, its corner 22.4% of the art).
        let art = mini * 0.806
        let edgeGap = (box.width - grid) / 2 + (mini - art) / 2
        let radius = art * 0.224 + edgeGap
        let shape = NSBezierPath(cgPath: RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: box).cgPath)
        NSColor.white.withAlphaComponent(0.26).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.35).setStroke()
        shape.lineWidth = max(1, box.width * 0.012)
        shape.stroke()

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

extension Image {
    /// Shows a rendered bitmap as its CGImage, so Core Animation can use it as is
    /// instead of keeping a second copy of every cell.
    init(cell ns: NSImage) {
        if let cg = ns.cgImage(forProposedRect: nil, context: nil, hints: nil), ns.size.width > 0 {
            self.init(decorative: cg, scale: CGFloat(cg.width) / ns.size.width)
        } else {
            self.init(nsImage: ns)
        }
    }
}
