import AppKit

/// Which picture Glade shows as its own icon (Finder, its own grid, About).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case glade, gladeDark, macos
    var id: String { rawValue }

    var title: String {
        switch self {
        case .glade: "Glade"
        case .gladeDark: L("Glade ciemna")
        case .macos: "macOS"
        }
    }

    /// The picture for this choice. The macOS one is read from the system at run time, never shipped.
    var image: NSImage? {
        switch self {
        case .glade: AppIconSwitcher.bundled
        case .gladeDark: NSImage(named: "GladeDarkIcon")
        case .macos:
            ["/System/Applications/Apps.app", "/System/Applications/Launchpad.app"]
                .first { FileManager.default.fileExists(atPath: $0) }
                .map { NSWorkspace.shared.icon(forFile: $0) }
        }
    }
}

enum AppIconSwitcher {
    /// Glade's own icon from the bundle, before any custom one is set.
    static let bundled: NSImage? = {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String else { return nil }
        return NSImage(named: name)
    }()

    private static var bundlePath: String { Bundle.main.bundlePath }
    private static var hasCustomIcon: Bool { FileManager.default.fileExists(atPath: bundlePath + "/Icon\r") }

    /// Shows the choice in Glade itself and in Finder. Updates replace the app bundle,
    /// so this runs again at every launch.
    static func apply(_ choice: AppIconChoice) {
        if choice == .glade {
            NSApp.applicationIconImage = nil
            if hasCustomIcon { NSWorkspace.shared.setIcon(nil, forFile: bundlePath, options: []) }
            return
        }
        guard let image = choice.image else { return }
        NSApp.applicationIconImage = image
        NSWorkspace.shared.setIcon(image, forFile: bundlePath, options: [])
    }
}
