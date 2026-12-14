import AppKit
import AVFoundation
import CoreImage
import ScreenCaptureKit
import os

/// Finds the picture that is on the desktop right now, clean (no windows, no icons), and blurs it.
///
/// For Aerial and other moving wallpapers macOS gives apps only a placeholder (DefaultDesktop.heic),
/// so we read the wallpaper settings ourselves (~/Library/Application Support/com.apple.wallpaper)
/// and take a frame from the wallpaper's video. Needs no permission.
nonisolated enum WallpaperSource {
    private static let log = Logger(subsystem: "pl.glade.Glade", category: "wallpaper")
    private static let placeholder = "/System/Library/CoreServices/DefaultDesktop.heic"
    private static let wallpaperDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.wallpaper")

    /// One context for every blur: making one is costly.
    private static let context = CIContext()

    /// The result is blurred anyway, so a quarter of the screen size looks the same and costs a sixteenth.
    static func blurred(displayID: CGDirectDisplayID, fileURL: URL?, size full: CGSize) async -> CGImage? {
        let size = CGSize(width: (full.width / 4).rounded(), height: (full.height / 4).rounded())
        if let image = await currentWallpaper(fileURL: fileURL) {
            return blur(image, size: size)
        }
        // Last resort, only if the permission was already given some other way.
        if CGPreflightScreenCaptureAccess(), let shot = await captureWallpaperLayer(displayID: displayID, size: size) {
            return blur(CIImage(cgImage: shot), size: size)
        }
        return nil
    }


    // MARK: - From the wallpaper settings

    private static func currentWallpaper(fileURL: URL?) async -> CIImage? {
        if let choice = currentChoice() {
            if let assetID = choice.assetID, let image = await aerialFrame(assetID: assetID) { return image }
            for url in choice.files {
                if let image = CIImage(contentsOf: url) { return image }
            }
        }
        if let url = fileURL, url.path != placeholder, let image = CIImage(contentsOf: url) { return image }
        return nil
    }

    private struct Choice {
        var provider: String
        var assetID: String?
        var files: [URL]
    }

    /// The wallpaper chosen for all spaces and displays (the usual setup), from Store/Index.plist.
    private static func currentChoice() -> Choice? {
        let index = wallpaperDir.appendingPathComponent("Store/Index.plist")
        guard let data = try? Data(contentsOf: index),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let start = root["AllSpacesAndDisplays"] ?? root["SystemDefault"]
        guard let choiceDict = findChoice(in: start) else { return nil }

        var choice = Choice(provider: choiceDict["Provider"] as? String ?? "", assetID: nil, files: [])
        if let config = choiceDict["Configuration"] as? Data,
           let plist = try? PropertyListSerialization.propertyList(from: config, format: nil) {
            if let dict = plist as? [String: Any] { choice.assetID = dict["assetID"] as? String }
            choice.files += urls(in: plist)
        }
        if let files = choiceDict["Files"] { choice.files += urls(in: files) }
        log.debug("Wallpaper \(choice.provider, privacy: .public) asset \(choice.assetID ?? "-", privacy: .public)")
        return choice
    }

    /// First "Choices" entry, wherever the settings nest it (Linked, Desktop, Content…).
    private static func findChoice(in value: Any?) -> [String: Any]? {
        guard let dict = value as? [String: Any] else { return nil }
        if let choices = dict["Choices"] as? [[String: Any]], let first = choices.first { return first }
        for key in ["Linked", "Desktop", "Content"] {
            if let found = findChoice(in: dict[key]) { return found }
        }
        for (_, v) in dict { if let found = findChoice(in: v) { return found } }
        return nil
    }

    /// Picture files named anywhere in a settings value.
    private static func urls(in value: Any) -> [URL] {
        switch value {
        case let s as String:
            if s.hasPrefix("file://"), let url = URL(string: s) { return [url] }
            if s.hasPrefix("/") { return [URL(fileURLWithPath: s)] }
            return []
        case let d as [String: Any]: return d.values.flatMap(urls(in:))
        case let a as [Any]: return a.flatMap(urls(in:))
        default: return []
        }
    }

    /// The frame an Aerial wallpaper rests on, from its downloaded video (or its thumbnail).
    private static func aerialFrame(assetID: String) async -> CIImage? {
        var videos = [wallpaperDir.appendingPathComponent("aerials/videos/\(assetID).mov")]
        let system = URL(fileURLWithPath: "/Library/Application Support/com.apple.idleassetsd/Customer")
        if let folders = try? FileManager.default.contentsOfDirectory(at: system, includingPropertiesForKeys: nil) {
            videos += folders.map { $0.appendingPathComponent("\(assetID).mov") }
        }
        for url in videos where FileManager.default.fileExists(atPath: url.path) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1600, height: 1600)   // it is blurred anyway
            if let (frame, _) = try? await generator.image(at: .zero) { return CIImage(cgImage: frame) }
        }
        let thumb = wallpaperDir.appendingPathComponent("aerials/thumbnails/\(assetID).png")
        return CIImage(contentsOf: thumb)
    }

    // MARK: - Screen capture fallback

    private static func captureWallpaperLayer(displayID: CGDirectDisplayID, size: CGSize) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
            let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            let wallpaper = content.windows.filter { w in
                let isWallpaper = (w.owningApplication?.bundleIdentifier ?? "").localizedCaseInsensitiveContains("wallpaper")
                    || w.owningApplication?.applicationName == "Wallpaper"
                return isWallpaper && w.windowLayer < iconLevel && w.frame.intersects(display.frame)
            }
            guard !wallpaper.isEmpty else { return nil }
            let filter = SCContentFilter(display: display, including: wallpaper)
            let config = SCStreamConfiguration()
            config.width = Int(size.width)
            config.height = Int(size.height)
            config.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            log.error("Wallpaper capture failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Blur

    /// Scaled to fill the screen, softly blurred, slightly more saturated.
    static func blur(_ source: CIImage, size: CGSize) -> CGImage? {
        guard source.extent.width > 0 else { return nil }
        let scale = max(size.width / source.extent.width, size.height / source.extent.height)
        // Clamp before scaling: scaling leaves a half-transparent edge column, and the blur would
        // spread it into a see-through band along the screen edge.
        let extent = source.extent
        let image = source.clampedToExtent().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let e = extent.applying(CGAffineTransform(scaleX: scale, y: scale))
        let crop = CGRect(x: (e.midX - size.width / 2).rounded(), y: (e.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height)
        let output = image
            .applyingGaussianBlur(sigma: 10)
            .settingAlphaOne(in: .infinite)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.15,
                kCIInputBrightnessKey: 0.0,
            ])
            .cropped(to: crop)
        return context.createCGImage(output, from: crop)
    }
}
