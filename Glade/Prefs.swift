import Foundation
import Combine
import Carbon.HIToolbox

/// Translated text for a Polish key (English lives in en.lproj/Localizable.strings).
nonisolated func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// L with %@ / %d placeholders filled in.
nonisolated func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), arguments: args)
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, pl, en
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: L("Systemowy")
        case .pl: "Polski"
        case .en: "English"
        }
    }
}

enum BackgroundStyle: String, CaseIterable, Identifiable {
    case wallpaper, glass
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wallpaper: L("Tapeta")
        case .glass: L("Szkło")
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: L("Systemowy")
        case .light: L("Jasny")
        case .dark: L("Ciemny")
        }
    }
}

enum SortMode: String, CaseIterable, Identifiable {
    case custom, name, dateAdded, lastOpened, mostUsed
    var id: String { rawValue }
    var title: String {
        switch self {
        case .custom: L("Własna")
        case .name: L("Nazwa")
        case .dateAdded: L("Data dodania")
        case .lastOpened: L("Ostatnio otwierane")
        case .mostUsed: L("Najczęściej używane")
        }
    }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case fullScreen, window
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fullScreen: L("Pełny ekran")
        case .window: L("Okno")
        }
    }
}

enum HotCorner: String, CaseIterable, Identifiable {
    case off, topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: L("Wyłączony")
        case .topLeft: L("Lewy górny")
        case .topRight: L("Prawy górny")
        case .bottomLeft: L("Lewy dolny")
        case .bottomRight: L("Prawy dolny")
        }
    }
}

enum ScreenChoice: String, CaseIterable, Identifiable {
    case main, mouse
    var id: String { rawValue }
    var title: String {
        switch self {
        case .main: L("Ekran główny")
        case .mouse: L("Ekran z kursorem")
        }
    }
}

/// A recorded keyboard shortcut (Carbon key code and modifiers).
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    static let f4 = Shortcut(keyCode: UInt32(kVK_F4), modifiers: 0, display: "F4")
}

/// User settings, stored in UserDefaults.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard

    // Grid and look
    @Published var columns: Int { didSet { d.set(columns, forKey: "columns") } }
    @Published var rows: Int { didSet { d.set(rows, forKey: "rows") } }
    @Published var iconScale: Double { didSet { d.set(iconScale, forKey: "iconScale") } }
    @Published var showNames: Bool { didSet { d.set(showNames, forKey: "showNames") } }
    @Published var background: BackgroundStyle { didSet { d.set(background.rawValue, forKey: "background") } }
    @Published var appIcon: AppIconChoice { didSet { d.set(appIcon.rawValue, forKey: "appIcon") } }
    @Published var displayMode: DisplayMode { didSet { d.set(displayMode.rawValue, forKey: "displayMode") } }
    @Published var sortMode: SortMode { didSet { d.set(sortMode.rawValue, forKey: "sortMode") } }

    // Opening
    @Published var shortcut: Shortcut? { didSet { saveShortcut() } }
    @Published var systemKey: Bool { didSet { d.set(systemKey, forKey: "systemKey") } }
    @Published var hotCorner: HotCorner { didSet { d.set(hotCorner.rawValue, forKey: "hotCorner") } }
    /// Hot corner fires only with this key held (0 none, 1 ⌘, 2 ⌥, 3 ⌃, 4 ⇧), to avoid accidents.
    @Published var hotCornerModifier: Int { didSet { d.set(hotCornerModifier, forKey: "hotCornerModifier") } }
    @Published var hideDock: Bool { didSet { d.set(hideDock, forKey: "hideDock") } }
    @Published var showInDock: Bool { didSet { d.set(showInDock, forKey: "showInDock") } }
    @Published var clickEmptyToClose: Bool { didSet { d.set(clickEmptyToClose, forKey: "clickEmptyToClose") } }
    /// Interface language; takes effect after a restart.
    @Published var language: AppLanguage {
        didSet {
            d.set(language.rawValue, forKey: "language")
            if language == .system { d.removeObject(forKey: "AppleLanguages") } else { d.set([language.rawValue], forKey: "AppleLanguages") }
        }
    }
    @Published var appearance: AppearanceMode { didSet { d.set(appearance.rawValue, forKey: "appearance") } }
    @Published var showMenuBarIcon: Bool { didSet { d.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }

    // Behaviour
    @Published var screen: ScreenChoice { didSet { d.set(screen.rawValue, forKey: "screen") } }
    /// Minutes away after which Glade opens on page one again. -1 never, 0 always.
    @Published var returnAfter: Int { didSet { d.set(returnAfter, forKey: "returnAfter") } }
    @Published var optionToUninstall: Bool { didSet { d.set(optionToUninstall, forKey: "optionToUninstall") } }

    // Apps
    @Published var extraSources: [String] { didSet { d.set(extraSources, forKey: "extraSources") } }
    @Published var showHiddenInSearch: Bool { didSet { d.set(showHiddenInSearch, forKey: "showHiddenInSearch") } }

    private init() {
        d.register(defaults: [
            "columns": 7, "rows": 5, "iconScale": 1.0, "showNames": true,
            "background": BackgroundStyle.wallpaper.rawValue, "displayMode": DisplayMode.fullScreen.rawValue,
            "sortMode": SortMode.custom.rawValue, "systemKey": false, "hotCorner": HotCorner.off.rawValue,
            "showMenuBarIcon": true, "appearance": AppearanceMode.system.rawValue, "screen": ScreenChoice.mouse.rawValue, "returnAfter": 5,
            "optionToUninstall": true, "hotCornerModifier": 0, "clickEmptyToClose": true, "hideDock": true, "extraSources": [String](), "showHiddenInSearch": false,
        ])
        columns = d.integer(forKey: "columns")
        rows = d.integer(forKey: "rows")
        iconScale = d.double(forKey: "iconScale")
        showNames = d.bool(forKey: "showNames")
        background = BackgroundStyle(rawValue: d.string(forKey: "background") ?? "") ?? .wallpaper
        appIcon = AppIconChoice(rawValue: d.string(forKey: "appIcon") ?? "") ?? .glade
        displayMode = DisplayMode(rawValue: d.string(forKey: "displayMode") ?? "") ?? .fullScreen
        sortMode = SortMode(rawValue: d.string(forKey: "sortMode") ?? "") ?? .custom
        systemKey = d.bool(forKey: "systemKey")
        hotCorner = HotCorner(rawValue: d.string(forKey: "hotCorner") ?? "") ?? .off
        hotCornerModifier = d.integer(forKey: "hotCornerModifier")
        hideDock = d.bool(forKey: "hideDock")
        showInDock = d.bool(forKey: "showInDock")
        clickEmptyToClose = d.bool(forKey: "clickEmptyToClose")
        language = AppLanguage(rawValue: d.string(forKey: "language") ?? "") ?? .system
        appearance = AppearanceMode(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        showMenuBarIcon = d.bool(forKey: "showMenuBarIcon")
        screen = ScreenChoice(rawValue: d.string(forKey: "screen") ?? "") ?? .mouse
        returnAfter = d.integer(forKey: "returnAfter")
        optionToUninstall = d.bool(forKey: "optionToUninstall")
        extraSources = d.stringArray(forKey: "extraSources") ?? []
        showHiddenInSearch = d.bool(forKey: "showHiddenInSearch")

        if let data = d.data(forKey: "shortcut") {
            shortcut = try? JSONDecoder().decode(Shortcut?.self, from: data) ?? nil
        } else {
            shortcut = .f4
        }
    }

    private func saveShortcut() {
        if let data = try? JSONEncoder().encode(shortcut) { d.set(data, forKey: "shortcut") }
    }
}
